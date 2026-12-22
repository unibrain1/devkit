#!/usr/bin/env bash
# shellcheck shell=bash
# The devkit pin line. Sourced by flow-template and flow-devkit-pins, so
# both scripts move the same lines.
#
# pin_re matches a "uses: unibrain1/devkit/<path>" line whose ref is "@main"
# (no comment is allowed after it), or "@<40 hex>" with an optional
# "# vX.Y.Z" comment. A tag ref, or another repo's SHA line, does not match.
# The groups:
#   1  the text before "@" (indent, optional "- ", "uses:", the path)
#   2  the optional "- " (not used by the scripts)
#   3  the old ref, with its comment
#   4  the comment of the old ref, with the space before it (empty if none)
#   5  the trailing white space (a "\r" of a CRLF file, spaces, tabs)
# A sed that edits a line must put group 5 back after the new text, so the
# line keeps its trailing bytes. It needs ~ as its delimiter, because pin_re
# has |.
# shellcheck disable=SC2034 # used by the scripts that source this file
pin_re='^([[:space:]]*(-[[:space:]]+)?uses:[[:space:]]+unibrain1/devkit/[^@[:space:]]+)@(main|[0-9a-f]{40}([[:space:]]+#[[:space:]]*v[0-9]+\.[0-9]+\.[0-9]+)?)([[:space:]]*)$'
