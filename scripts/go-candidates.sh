#!/usr/bin/env bash
# go-candidates.sh <dir>
#
# The candidates for govulncheck in an exported image filesystem (finding
# F21, Req 6.13): every regular file below <dir> whose first four bytes are
# the ELF magic (0x7f 'E' 'L' 'F'), whatever its size or name. Printed one per
# line, the path below <dir>, sorted. Symlinks are not followed. A <dir> that
# does not exist or cannot be read: exit 2 by name. A file inside that cannot
# be read: exit 1 by name, never skipped.
#
# Stub (RED): not written yet.
exit 0
