#!/usr/bin/env bash
# Deploy and test ErebOS hosts. This is the only way the nixos-admin agent can
# touch a host, so the guardrails live here and not just in its prompt.
#
# Exit codes: 0 ok, 1 failed, 2 refused or bad usage, 3 node down (nothing deployed)
set -uo pipefail

DEPLOY_RS="github:serokell/deploy-rs"
REBUILD_USER="deathraymind" # SSH user for `rebuild`; deploy-rs nodes use the flake's sshUser
SSH=(ssh -o BatchMode=yes -o ConnectTimeout=5 -o ServerAliveInterval=15)

die() {
        echo "REFUSED: $*" >&2
        exit 2
}

cd "$(dirname "${BASH_SOURCE[0]}")/.." || exit 2
[[ -f flake.nix ]] || die "no flake.nix in $PWD"
LOG="$(git rev-parse --git-path cluster-deploy.log)" || die "not a git repo"
STAMP="$(git rev-parse --git-path cluster-deploy.pass)"

declare -A IP SSH_USER PROFILE_USER ASKS_PASSWORD BASELINE
NODES=() UP=() DOWN=()

nix_eval() { nix --extra-experimental-features 'nix-command flakes' eval --raw "$@" 2>>"$LOG"; }

valid_name() { [[ "$1" =~ ^[A-Za-z0-9][A-Za-z0-9_-]*$ ]] || die "bad host name: $1"; }

load_nodes() {
        local out name
        # shellcheck disable=SC2016
        out="$(nix_eval .#deploy.nodes --apply 'ns: builtins.concatStringsSep "\n" (map (n:
    let d = ns.${n}; p = d.profiles.system;
        ssh = p.sshUser or d.sshUser or "deathraymind";
        ask = p.interactiveSudo or d.interactiveSudo or false;
    in "${n} ${d.hostname} ${ssh} ${p.user or d.user or ssh} ${if ask then "yes" else "no"}"
  ) (builtins.attrNames ns))')" || {
                echo "FAILED: could not read deploy.nodes"
                show_log
                exit 1
        }
        while read -r name ip ssh_user user asks; do
                [[ -n "$name" ]] || continue
                NODES+=("$name")
                IP[$name]="$ip" SSH_USER[$name]="$ssh_user" PROFILE_USER[$name]="$user" ASKS_PASSWORD[$name]="$asks"
        done <<<"$out"
        ((${#NODES[@]})) || die "deploy.nodes is empty"
}

# Turns "all" or a list of names into TARGETS.
pick() {
        (($#)) || die "name at least one node, or 'all'"
        if [[ "$*" == all ]]; then
                TARGETS=("${NODES[@]}")
                return
        fi
        TARGETS=()
        local n
        for n in "$@"; do
                valid_name "$n"
                [[ -n "${IP[$n]:-}" ]] || die "'$n' is not in deploy.nodes (have: ${NODES[*]})"
                TARGETS+=("$n")
        done
}

show_log() { grep -v 'evaluation warning' "$LOG" | tail -n 40; }

# Fills UP and DOWN. A node counts as up only if SSH works.
probe() {
        local n ping
        UP=() DOWN=()
        for n in "$@"; do
                if ping -c 2 -W 2 "${IP[$n]}" >/dev/null 2>&1; then ping=ok; else ping=FAIL; fi
                if "${SSH[@]}" "${SSH_USER[$n]}@${IP[$n]}" true </dev/null 2>>"$LOG"; then
                        UP+=("$n")
                        echo "UP    $n ${IP[$n]} (ping $ping, ssh ok)"
                else
                        DOWN+=("$n")
                        echo "DOWN  $n ${IP[$n]} (ping $ping, ssh FAIL)"
                fi
        done
}

failed_units() { # user@addr
        "${SSH[@]}" "$1" "systemctl --failed --no-legend --plain | cut -d' ' -f1 | tr '\n' ' '" </dev/null 2>/dev/null
}

need_sudo() { # user@addr
        "${SSH[@]}" "$1" sudo -n true </dev/null 2>>"$LOG" ||
                die "passwordless sudo does not work on $1. Is modules/common/deploy-access.nix live there?"
}

# Runs every test on one host. Changes nothing. Returns 1 if any test failed.
check_host() { # config-name user@addr [units that had already failed]
        local cfg="$1" dest="$2" base="${3-}" want want_name out
        echo "--- $cfg ($dest)"
        want="$(nix_eval ".#nixosConfigurations.$cfg.config.system.build.toplevel")" &&
                want_name="$(nix_eval ".#nixosConfigurations.$cfg.config.networking.hostName")" ||
                {
                        echo "FAIL  eval: $cfg does not evaluate"
                        show_log
                        return 1
                }
        out="$(
                "${SSH[@]}" "$dest" bash -s -- "$want" "$want_name" "'$base'" 2>>"$LOG" <<'REMOTE'
want="$1" want_name="$2" base=" $3 "
t() { printf '%-5s %s: %s\n' "$1" "$2" "$3"; }

have="$(uname -n)"
[ "$have" = "$want_name" ] && t PASS hostname "$have" || t FAIL hostname "is $have, flake says $want_name"

now="$(readlink -f /run/current-system)"
[ "$now" = "$want" ] && t PASS running "matches the flake" || t FAIL running "is $now, flake builds $want"

# deploy-rs wraps the system in its own store path, so resolve a file inside it.
boot="$(dirname "$(readlink -f /nix/var/nix/profiles/system/nixos-version)")"
[ "$boot" = "$want" ] && t PASS boot "next boot uses this build" || t FAIL boot "next boot uses $boot"

new="" old=""
for u in $(systemctl --failed --no-legend --plain | cut -d' ' -f1); do
  case "$base" in *" $u "*) old="$old $u" ;; *) new="$new $u" ;; esac
done
if [ -n "$new" ]; then t FAIL services "failed:$new"
elif [ -n "$old" ]; then t WARN services "already failed before the deploy:$old"
else t PASS services "none failed"; fi

if [ "$(readlink -f /run/booted-system/kernel)" = "$(readlink -f /run/current-system/kernel)" ]; then
  t PASS kernel "no reboot needed"
else t WARN kernel "reboot needed to use the new kernel"; fi

full="$(df -P / /nix /boot 2>/dev/null | awk 'NR>1 && int($5)>=85 {print $6" "$5}' | sort -u | tr '\n' ' ')"
[ -z "$full" ] && t PASS disk "under 85%" || t WARN disk "nearly full: $full"

if command -v zpool >/dev/null; then
  z="$(zpool status -x 2>&1 | head -n 3 | tr '\n' ' ')"
  case "$z" in *"all pools are healthy"*|*"no pools available"*) t PASS zfs "$z" ;; *) t FAIL zfs "$z" ;; esac
fi

if command -v incus >/dev/null; then
  if c="$(sudo -n incus cluster list -f csv 2>&1)"; then
    bad="$(printf '%s\n' "$c" | grep -v ',ONLINE,' | cut -d, -f1 | tr '\n' ' ')"
    [ -z "${bad// /}" ] && t PASS incus "all members online" || t WARN incus "not online: $bad"
  else t WARN incus "could not read cluster: $(printf '%s' "$c" | head -n 1)"; fi
fi
echo DONE
REMOTE
        )"
        printf '%s\n' "$out" | grep -v '^DONE$'
        if ! grep -q '^DONE$' <<<"$out"; then
                echo "FAIL  ssh: lost connection before the tests finished"
                return 1
        fi
        ! grep -q '^FAIL' <<<"$out"
}

# Hash of every tracked file as it is on disk now, which is what the flake builds.
tree_hash() (
        tmp="$(mktemp)"
        trap 'rm -f "$tmp"' EXIT
        cp "$(git rev-parse --git-path index)" "$tmp"
        export GIT_INDEX_FILE="$tmp"
        git add -u . && git write-tree
)

mark_passed() { # tree host...
        local tree="$1"
        shift
        [[ "$(head -n 1 "$STAMP" 2>/dev/null)" == "$tree" ]] || echo "$tree" >"$STAMP"
        printf '%s\n' "$@" >>"$STAMP"
}

run_deploy() { # deploy-rs args; uses TARGETS
        local n tree rc bad=0
        tree="$(tree_hash)" || die "could not hash the repo"
        for n in "${TARGETS[@]}"; do
                [[ "${PROFILE_USER[$n]}" == root ]] || die "$n needs user = \"root\" in deploy.nodes"
                [[ "${ASKS_PASSWORD[$n]}" == no ]] || die "$n has interactiveSudo = true, which would hang waiting for a password"
        done
        probe "${TARGETS[@]}"
        if ((${#DOWN[@]})); then
                echo
                echo "NOTHING DEPLOYED. Down: ${DOWN[*]}"
                if ((${#UP[@]})); then echo "To continue without them: scripts/cluster.sh deploy ${UP[*]}"; fi
                exit 3
        fi
        for n in "${TARGETS[@]}"; do
                need_sudo "${SSH_USER[$n]}@${IP[$n]}"
                BASELINE[$n]="$(failed_units "${SSH_USER[$n]}@${IP[$n]}")"
        done

        echo
        echo "Deploying: ${TARGETS[*]}"
        nix --extra-experimental-features 'nix-command flakes' run "$DEPLOY_RS" -- "$@" </dev/null >>"$LOG" 2>&1
        rc=$?
        if ((rc)); then
                echo "DEPLOY FAILED (exit $rc). deploy-rs rolls back nodes it had already changed. Log:"
                show_log
                exit 1
        fi
        echo "Deploy finished. Testing."
        for n in "${TARGETS[@]}"; do
                if check_host "$n" "${SSH_USER[$n]}@${IP[$n]}" "${BASELINE[$n]}"; then mark_passed "$tree" "$n"; else bad=1; fi
        done
        echo
        if ((bad)); then
                rm -f "$STAMP"
                echo "RESULT: deployed, but some tests FAILED. Do not commit."
                exit 1
        fi
        echo "RESULT: all tests passed on ${TARGETS[*]}"
}

lock() {
        exec 9>"$(git rev-parse --git-path cluster-deploy.lock)"
        flock -n 9 || die "another deploy is running"
}

cmd="${1-}"
shift || true
: >"$LOG"
case "$cmd" in
nodes)
        load_nodes
        for n in "${NODES[@]}"; do echo "$n ${IP[$n]} ssh=${SSH_USER[$n]} activates-as=${PROFILE_USER[$n]}"; done
        ;;

status)
        load_nodes
        probe "${NODES[@]}"
        ;;

check)
        load_nodes
        pick "$@"
        probe "${TARGETS[@]}"
        bad=0
        for n in "${UP[@]}"; do check_host "$n" "${SSH_USER[$n]}@${IP[$n]}" || bad=1; done
        ((${#DOWN[@]} == 0)) || {
                echo "Not tested, down: ${DOWN[*]}"
                exit 3
        }
        exit "$bad"
        ;;

deploy)
        lock
        load_nodes
        pick "$@"
        if [[ "$*" == all ]]; then run_deploy -s .; else run_deploy -s --targets "${TARGETS[@]/#/.#}"; fi
        ;;

oneshot)
        (($# == 1)) && [[ "$1" != all ]] || die "oneshot takes exactly one node"
        lock
        load_nodes
        pick "$1"
        run_deploy -s --remote-build ".#$1"
        ;;

rebuild)
        (($# == 2)) || { (($# == 3)) && [[ "$3" == --remote-build ]]; } || die "usage: rebuild <host> <address> [--remote-build]"
        valid_name "$1"
        [[ "$2" =~ ^[A-Za-z0-9][A-Za-z0-9.-]*$ ]] || die "bad address: $2"
        lock
        load_nodes
        [[ -z "${IP[$1]:-}" ]] || die "$1 is a deploy-rs node, use: deploy $1"
        dest="$REBUILD_USER@$2"
        want_name="$(nix_eval ".#nixosConfigurations.$1.config.networking.hostName")" || {
                echo "FAILED: $1 does not evaluate"
                show_log
                exit 1
        }
        if ! have="$("${SSH[@]}" "$dest" uname -n </dev/null 2>>"$LOG")"; then
                echo "DOWN  $1 $2. NOTHING DEPLOYED."
                exit 3
        fi
        # Stops a wrong address from putting one host's config on another.
        [[ "$have" == "$want_name" ]] || die "$2 is '$have', but config $1 is for '$want_name'"
        need_sudo "$dest"
        tree="$(tree_hash)"
        base="$(failed_units "$dest")"
        args=(switch --flake ".#$1" --target-host "$dest" --sudo)
        if (($# == 3)); then args+=(--build-host "$dest"); fi
        echo "Rebuilding $1 at $2"
        if ! nixos-rebuild "${args[@]}" </dev/null >>"$LOG" 2>&1; then
                echo "REBUILD FAILED. There is no automatic rollback here, so check the host. Log:"
                show_log
                exit 1
        fi
        if check_host "$1" "$dest" "$base"; then
                mark_passed "$tree" "$1"
                echo "RESULT: all tests passed on $1"
        else
                rm -f "$STAMP"
                echo "RESULT: updated, but some tests FAILED. Do not commit."
                exit 1
        fi
        ;;

commit)
        msg="${1-}"
        (($# == 1)) && [[ "$msg" != *$'\n'* ]] && ((${#msg} >= 15 && ${#msg} <= 100)) || die "give one single-line message of 15 to 100 characters"
        [[ -f "$STAMP" ]] || die "no passing deploy to commit"
        [[ "$(tree_hash)" == "$(head -n 1 "$STAMP")" ]] || die "files changed since the last passing deploy. Deploy again first."
        changes="$(git diff HEAD)" || die "could not read the diff"
        if grep -qE '^\+.*(BEGIN [A-Z ]*PRIVATE KEY|AGE-SECRET-KEY-1)' <<<"$changes"; then die "the diff contains a private key"; fi
        git add -u . || exit 1
        if git diff --cached --quiet; then
                echo "Nothing to commit."
                exit 0
        fi
        git commit -q -m "$msg" -m "Deployed and tested: $(tail -n +2 "$STAMP" | sort -u | paste -sd' ')" || exit 1
        git log --stat -1 --format='Committed %h: %s%n%b'
        ;;

push)
        (($# == 0)) || die "push takes no arguments"
        branch="$(git symbolic-ref --short HEAD)" || die "not on a branch"
        git push origin "$branch"
        ;;

*) die "commands: nodes, status, check, deploy, oneshot, rebuild, commit, push" ;;
esac
