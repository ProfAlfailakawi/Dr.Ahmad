#!/usr/bin/env bash
# يرفع التزام المهمة التلقائية إلى main بمفتاحٍ خاص بهذا المستودع.
# قاعدة main تشترط طلب دمج، وGITHUB_TOKEN لا يُستثنى منها في مستودع شخصي.
# المفتاح لا يظهر إلا في خطوة الرفع، ويُمسح ملفه عند الخروج.
# الدفع بمفتاح يطلق حدث push (بخلاف GITHUB_TOKEN)، فكل التزام آلي يحمل [skip ci].
set -euo pipefail

if [ -z "${MAIN_PUSH_KEY:-}" ]; then
  echo "::error::MAIN_PUSH_KEY غير متاح لهذه الخطوة."
  exit 1
fi

umask 077
dir="$(mktemp -d)"
trap 'rm -rf "$dir"' EXIT
printf '%s\n' "$MAIN_PUSH_KEY" > "$dir/key"
# https://api.github.com/meta
echo 'github.com ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIOMqqnkVzrm0SdG6UOoqKLsabgH5C9okWi0dh2l9GKJl' > "$dir/known_hosts"

export GIT_SSH_COMMAND="ssh -F /dev/null -i $dir/key -o IdentitiesOnly=yes -o BatchMode=yes -o StrictHostKeyChecking=yes -o UserKnownHostsFile=$dir/known_hosts"
git -c "remote.origin.pushurl=git@github.com:${GITHUB_REPOSITORY}.git" push origin HEAD:main
