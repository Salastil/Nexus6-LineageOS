#!/bin/bash
# Run the command as a user matching the host's uid/gid (NEXUS6_UID /
# NEXUS6_GID), so files in the bind-mounted /work stay owned by the host
# user. The user needs a real passwd entry: repo runs `ssh -V`, which aborts
# for a uid that has none.
set -e

uid="${NEXUS6_UID:-}"
gid="${NEXUS6_GID:-${uid}}"

if [[ "$(id -u)" -eq 0 && -n "${uid}" && "${uid}" != 0 ]]; then
    getent group "${gid}" >/dev/null || groupadd -g "${gid}" builder
    getent passwd "${uid}" >/dev/null || useradd -u "${uid}" -g "${gid}" -d "${HOME}" -M -s /bin/bash builder
    mkdir -p "${HOME}"
    chown "${uid}:${gid}" "${HOME}"
    exec setpriv --reuid="${uid}" --regid="${gid}" --init-groups "$@"
fi

exec "$@"
