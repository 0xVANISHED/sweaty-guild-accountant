# releases $1 again, next to $2 of the other addon
set -e
case $1 in
  goals-*) title="Sweaty Guild Goals ${1#goals-}" ;;
  *) title="Sweaty Guild Accountant $1" ;;
esac
gh release download "$1" --pattern "*.zip" --dir again
gh release create "$1-with-$2" again/*.zip --title "$title" --latest=false \
  --notes "nothing new, same zip as [$1](https://github.com/$GITHUB_REPOSITORY/releases/tag/$1)."
