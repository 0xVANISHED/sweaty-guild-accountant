# gets the last version of an addon ready for the packager
set -e
addon=$1
case $addon in
  accountant) prefix= name="Sweaty Guild Accountant" ;;
  goals) prefix=goals- name="Sweaty Guild Goals" ;;
  *) echo "which addon?"; exit 1 ;;
esac
tag=$(git describe --tags --abbrev=0 --match "${prefix}v[0-9]*" --exclude "*-with-*")
version=${tag#"$prefix"}
git checkout -q "refs/tags/$tag"
# the packager takes any tag on the commit, also the other addon's
git tag --points-at HEAD | grep -vxF "$tag" | xargs -r git tag -d
cp "$addon/releases/$version.md" CHANGELOG.md
sed -i "s/^## Version: .*/## Version: $version/" "$addon"/*/*.toc
echo "tag=$tag" >> "$GITHUB_OUTPUT"
echo "title=$name $version" >> "$GITHUB_OUTPUT"
# -n is the name of the zip, and of the file on curseforge
echo "args=-m $addon/.pkgmeta -n {package-name}-$version{classic}:$version{classic}" >> "$GITHUB_OUTPUT"
