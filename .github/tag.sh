# tags every addon with a new version in its releases folder. again = the tag of the one without
set -e
addons= new= again=
for addon in accountant goals; do
  case $addon in goals) prefix=goals- ;; *) prefix= ;; esac
  tag=$(ls $addon/releases 2> /dev/null | sed -n "s/^\(v[0-9].*\)\.md$/$prefix\1/p" | sort -V | tail -1)
  if [ "$GITHUB_REF_TYPE" = tag ]; then
    case $GITHUB_REF_NAME in "$prefix"v[0-9]*) tag=$GITHUB_REF_NAME ;; *) tag= ;; esac
  elif [ -n "$tag" ] && git rev-parse -q --verify "refs/tags/$tag" > /dev/null; then
    tag=
  elif [ -n "$tag" ]; then
    git push origin "HEAD:refs/tags/$tag"
  fi
  if [ -n "$tag" ]; then
    addons="$addons $addon" new=$tag
  else
    again=$(git describe --tags --abbrev=0 --match "${prefix}v[0-9]*" --exclude "*-with-*" 2> /dev/null || true)
  fi
done
if [ -z "$new" ]; then echo "::error::nothing new in accountant/releases or goals/releases"; exit 1; fi
echo "addons=$(echo $addons | jq -Rc 'split(" ")')" >> "$GITHUB_OUTPUT"
echo "new=$new" >> "$GITHUB_OUTPUT"
echo "again=$again" >> "$GITHUB_OUTPUT"
