#!/bin/bash
# Called only by the tag workflow after all builds and manifest checks.
set -euo pipefail
version=${1:?version}
dist=${2:?asset directory}
[[ "$GITHUB_REPOSITORY" == trywink/wink-transfer && "$GITHUB_REF" == "refs/tags/build/$version" ]]
[[ "$version" =~ ^(0|[1-9][0-9]*)\.(0|[1-9][0-9]*)\.(0|[1-9][0-9]*)$ ]]
source_commit=$(git rev-parse HEAD)
[[ "$source_commit" == "$(git rev-parse "$GITHUB_SHA^{commit}")" ]]
refs=$(git ls-remote origin "refs/tags/$version" "refs/tags/build/$version" "refs/tags/build/$version^{}")
if grep -Fq $'\t'"refs/tags/$version" <<< "$refs"; then
    echo "Tag $version already exists" >&2
    exit 1
fi
grep -Fq "$source_commit"$'\t'"refs/tags/build/$version" <<< "$refs"
(cd "$dist" && shasum -a 256 -c SHA256SUMS)
git config user.name 'github-actions[bot]'
git config user.email '41898282+github-actions[bot]@users.noreply.github.com'
git add -- Package.swift
git commit --only -m "Pin Wink Transfer $version to its Apple and Linux binaries" -- Package.swift
[[ "$(git diff --name-only "$source_commit" HEAD)" == Package.swift ]]
notes="Prebuilt Swift, Kotlin and Web packages. [Installation guide](https://github.com/$GITHUB_REPOSITORY/blob/$version/docs/INSTALLATION.md). Source: $source_commit."
# Upload to an unpublished draft first. Never move a tag or update an existing release.
endpoint="repos/$GITHUB_REPOSITORY/releases"
matching_releases() {
    gh api --paginate "$endpoint?per_page=100" |
        jq -sc --arg tag "$version" '[.[][] | select(.tag_name == $tag)]'
}
[[ "$(matching_releases)" == '[]' ]] || {
    echo "A release or draft already exists for $version. Inspect it before retrying." >&2
    exit 1
}
gh release create "$version" --draft --target "$source_commit" --title "Wink Transfer $version" --notes "$notes" "$dist"/*
draft=$(matching_releases)
id=$(jq -er --arg source "$source_commit" '
    select(length == 1) | .[0] | select(.draft and .target_commitish == $source) | .id' <<< "$draft")
(cd "$dist" && shasum -a 256 ./* | sed 's|  ./|  |' | LC_ALL=C sort) > "$RUNNER_TEMP/expected"
jq -er '.[0].assets[] | select(.state == "uploaded") | (.digest | sub("^sha256:"; "")) + "  " + .name' \
    <<< "$draft" | LC_ALL=C sort > "$RUNNER_TEMP/uploaded"
diff -u "$RUNNER_TEMP/expected" "$RUNNER_TEMP/uploaded"
git push origin "HEAD:refs/tags/$version"
final=$(git rev-parse HEAD)
[[ "$(git ls-remote origin "refs/tags/$version")" == "$final"$'\t'"refs/tags/$version" ]]
gh api --method PATCH "$endpoint/$id" -f target_commitish="$final" -F draft=false --silent
