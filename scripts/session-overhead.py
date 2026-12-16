#!/usr/bin/env python3
"""Measure session overhead from the Claude Code transcripts.

Read-only. The output has fixed labels, dates, counts, and shares only. It
never has message text, tool inputs, command arguments, paths, or project
names. The rules and the known limits are in docs/session-overhead.md.

Usage: python3 -I scripts/session-overhead.py YYYY-MM-DD
"""
import argparse
import collections
import datetime
import json
import os
import re
import statistics
import sys

REVIEW_AGENTS = {
    'flow:code-reviewer', 'flow:comment-analyzer', 'flow:pr-test-analyzer',
    'flow:silent-failure-hunter', 'flow:security-reviewer', 'flow:senior-architect',
    'flow:type-design-analyzer', 'flow:code-simplifier', 'flow:senior-ux-designer',
}
MILESTONE = {'plan-milestone', 'start-milestone', 'finish-milestone', 'review-milestone',
             'release-milestone', 'groom-backlog'}
# Keep the names of removed commands: older transcripts use them.
ISSUE = {'start-issue', 'execute-plan', 'finish-issue', 'review-pr', 'commit-push-pr',
         'address-pr-comments', 'ship-issue', 'new-issue', 'found'}
VAULT_COMMANDS = ('wrap', 'pickup', 'tidy')
TYPES = ('issue', 'milestone', 'dependabot', 'vault', 'other')
MIN_CALLS = 10
# The limit that /brain:wrap sets for itself.
WRAP_LIMIT = 8

# Only the flow: and brain: prefixes are removed. Another plugin can have a
# command with the same last part, for example commit-commands:commit-push-pr.
PREFIX = re.compile(r'^(?:flow|brain):')
COMMAND_TAG = re.compile(r'<command-name>/?([a-z:_-]+)</command-name>')
SLASH = re.compile(r'^/(?:(?:flow|brain):)?([a-z-]+)')
FLOW_SCRIPT = re.compile(r'(^|[\s;&|(])(flow-[a-z-]+)')
DATE = re.compile(r'\d{4}-\d{2}-\d{2}')
# Claude Code writes these as user messages, but the user did not type them.
NOTICES = ('<task-notification', '<local-command-', '[Request interrupted',
           'This session is being continued')


def category(name, tool_input):
    if name.startswith('mcp__baalda__'):
        return 'vault'
    if name == 'AskUserQuestion':
        return 'ask'
    if name in ('TaskCreate', 'TaskUpdate', 'TaskList', 'TaskGet', 'TodoWrite'):
        return 'tasks'
    if name == 'ToolSearch':
        return 'toolsearch'
    if name == 'Skill':
        return 'skill'
    if name in ('EnterPlanMode', 'ExitPlanMode'):
        return 'planmode'
    if name in ('Agent', 'Task'):
        agent = tool_input.get('subagent_type', '')
        return 'review-agent' if agent in REVIEW_AGENTS else 'work-agent'
    if name == 'Bash' and FLOW_SCRIPT.search(tool_input.get('command', '') or ''):
        return 'flow-script'
    return 'work'


def typed_text(entry, content):
    """Return the text of a user message, or '' for a tool result or a meta entry."""
    if entry.get('isMeta') or entry.get('isSidechain'):
        return ''
    if isinstance(content, str):
        return content
    if not isinstance(content, list):
        return ''
    blocks = [b for b in content if isinstance(b, dict)]
    if any(b.get('type') == 'tool_result' for b in blocks):
        return ''
    return ' '.join(b.get('text', '') for b in blocks if b.get('type') == 'text')


def commands_in(text):
    names = [PREFIX.sub('', name) for name in COMMAND_TAG.findall(text)]
    slash = SLASH.match(text.strip())
    if slash:
        names.append(slash.group(1))
    return names


class Session:
    def __init__(self):
        self.calls = collections.Counter()
        self.commands = collections.Counter()
        self.typed = 0
        self.first_text = ''
        self.start = ''
        # One number for each wrap: its vault calls.
        self.typed_wraps = []
        self.skill_wraps = []
        # The list whose last item is the open wrap, or None.
        self._open = None

    def add_message(self, text):
        self.typed += 1
        if not self.first_text:
            self.first_text = text[:300]
        names = set(commands_in(text))
        self.commands.update(names)
        if 'wrap' in names:
            self.typed_wraps.append(0)
            self._open = self.typed_wraps
        elif not text.lstrip().startswith(NOTICES):
            self._open = None

    def add_tool_call(self, name, tool_input):
        kind = category(name, tool_input)
        self.calls[kind] += 1
        if kind == 'vault' and self._open is not None:
            self._open[-1] += 1
        elif (kind == 'skill' and self._open is None
              and tool_input.get('skill') in ('wrap', 'brain:wrap')):
            self.skill_wraps.append(0)
            self._open = self.skill_wraps

    @property
    def total(self):
        return sum(self.calls.values())

    @property
    def wide(self):
        return self.total - self.calls['work'] - self.calls['work-agent']

    @property
    def narrow(self):
        return self.wide - self.calls['flow-script']

    @property
    def type(self):
        names = set(self.commands)
        if names & MILESTONE:
            return 'milestone'
        if names & ISSUE:
            return 'issue'
        first = self.first_text.lower()
        if 'dependabot' in first or re.search(r'\bbump(s|ed)?\b', first):
            return 'dependabot'
        if names & set(VAULT_COMMANDS) or (self.total and self.calls['vault'] / self.total > 0.6):
            return 'vault'
        return 'other'


def add_entry(session, entry):
    stamp = entry.get('timestamp')
    # The report prints the month, so free text must not get in here.
    if not session.start and isinstance(stamp, str) and DATE.match(stamp):
        session.start = stamp[:10]
    message = entry.get('message')
    content = message.get('content') if isinstance(message, dict) else None
    if entry.get('type') == 'user':
        text = typed_text(entry, content)
        if text:
            session.add_message(text)
    elif entry.get('type') == 'assistant' and isinstance(content, list):
        for block in content:
            if isinstance(block, dict) and block.get('type') == 'tool_use':
                tool_input = block.get('input')
                session.add_tool_call(block.get('name') or '',
                                      tool_input if isinstance(tool_input, dict) else {})


def scan(path, problems):
    session = Session()
    with open(path, encoding='utf-8', errors='ignore') as lines:
        for line in lines:
            try:
                add_entry(session, json.loads(line))
            except (ValueError, TypeError, AttributeError):
                # Not JSON, or a field with an unexpected type.
                problems['lines'] += 1
    return session


def load_sessions(root, since):
    sessions = []
    problems = collections.Counter()

    def count_folder(_error):
        problems['files or folders'] += 1

    scanned = 0
    for folder, _, files in os.walk(root, onerror=count_folder):
        parts = os.path.relpath(folder, root).split(os.sep)
        if any(part.startswith('subagents') for part in parts) or 'scratch-workspaces' in parts[0]:
            continue
        for name in files:
            if not name.endswith('.jsonl'):
                continue
            path = os.path.join(folder, name)
            try:
                changed = datetime.datetime.fromtimestamp(os.path.getmtime(path))
                if changed.strftime('%Y-%m-%d') < since:
                    continue
                session = scan(path, problems)
            except OSError:
                problems['files or folders'] += 1
                continue
            scanned += 1
            if session.total < MIN_CALLS or (session.start and session.start < since):
                continue
            sessions.append(session)
    if not scanned:
        print('session-overhead: found no transcript to read for this date.',
              file=sys.stderr)
    for kind, count in problems.items():
        print(f'session-overhead: could not read {count} {kind}.', file=sys.stderr)
    return sessions


def med(values):
    return round(statistics.median(values), 1) if values else 0


def p75(values):
    return round(sorted(values)[int(0.75 * (len(values) - 1))], 1) if values else 0


def wrap_line(label, wraps):
    over = sum(1 for calls in wraps if calls > WRAP_LIMIT)
    return (f'  {label:12} {len(wraps)} wraps; vault calls: median {med(wraps)}, p75 {p75(wraps)}, '
            f'max {max(wraps, default=0)}; over {WRAP_LIMIT} calls: {over}')


def report(sessions, since):
    print(f'sessions with >={MIN_CALLS} tool calls since {since}: {len(sessions)}')
    print(f"{'type':11}{'n':>5}{'med calls':>11}{'med typed':>11}{'narrow%':>9}{'wide%':>7}"
          f"{'p75 narrow%':>13}{'ask':>5}{'rev-ag':>8}{'vault':>7}")
    for kind in TYPES:
        group = [s for s in sessions if s.type == kind]
        if not group:
            continue
        narrow = [100 * s.narrow / s.total for s in group]
        wide = [100 * s.wide / s.total for s in group]
        print(f"{kind:11}{len(group):5}{med([s.total for s in group]):11}"
              f"{med([s.typed for s in group]):11}{med(narrow):9}{med(wide):7}{p75(narrow):13}"
              f"{med([s.calls['ask'] for s in group]):5}"
              f"{med([s.calls['review-agent'] for s in group]):8}"
              f"{med([s.calls['vault'] for s in group]):7}")

    total = sum(s.total for s in sessions)
    calls = sum((s.calls for s in sessions), collections.Counter())
    print('\nshare of all tool calls, all sessions:')
    for kind, count in calls.most_common():
        print(f'  {kind:13}{count:7}{100 * count / total:7.1f}%')

    commands = sum((s.commands for s in sessions), collections.Counter())
    counts = ', '.join(f'{name} {commands[name]}' for name in VAULT_COMMANDS)
    print(f'\ntyped vault commands: {counts}')
    wrapped = [s for s in sessions if s.typed_wraps]
    print(f"sessions with a typed wrap: {len(wrapped)}; "
          f"median vault calls in the session: {med([s.calls['vault'] for s in wrapped])}; "
          f"median share: {med([100 * s.calls['vault'] / s.total for s in wrapped])}%")
    print('each wrap:')
    print(wrap_line('typed', [calls for s in sessions for calls in s.typed_wraps]))
    print(wrap_line('Skill tool', [calls for s in sessions for calls in s.skill_wraps]))

    print('\nby month (all types): sessions, narrow% of calls')
    months = collections.defaultdict(list)
    for s in sessions:
        months[s.start[:7] or 'no date'].append(s)
    for month, group in sorted(months.items()):
        share = 100 * sum(s.narrow for s in group) / sum(s.total for s in group)
        print(f'  {month}  {len(group):4} sessions  {share:.1f}%')


def iso_date(value):
    try:
        return datetime.datetime.strptime(value, '%Y-%m-%d').strftime('%Y-%m-%d')
    except ValueError:
        raise argparse.ArgumentTypeError('the date must have the form YYYY-MM-DD') from None


def main():
    parser = argparse.ArgumentParser(
        description='Measure session overhead from the Claude Code transcripts.')
    parser.add_argument('since', type=iso_date, help='first session date, YYYY-MM-DD')
    parser.add_argument('--root', default=os.path.expanduser('~/.claude/projects'),
                        help='transcript folder (default: ~/.claude/projects)')
    args = parser.parse_args()
    if not os.path.isdir(args.root):
        parser.error('the transcript folder does not exist')
    report(load_sessions(args.root, args.since), args.since)


if __name__ == '__main__':
    main()
