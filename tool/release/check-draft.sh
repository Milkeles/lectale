#!/bin/bash
# Validate the draft and its tag against the workflow's checked-out commit.
set -euo pipefail

if ! [[ "$RELEASE_ID" =~ ^[1-9][0-9]*$ ]]; then
    echo 'Invalid release ID' >&2
    exit 1
fi

release=$(gh api "repos/$GITHUB_REPOSITORY/releases/$RELEASE_ID")
if ! jq -e --arg id "$RELEASE_ID" --arg tag "$GITHUB_REF_NAME" --arg sha "$GITHUB_SHA" '
    (.id | tostring) == $id and .tag_name == $tag and .target_commitish == $sha
    and .draft == true and .prerelease == false
' <<< "$release" > /dev/null; then
    echo 'Release ID, tag, commit or draft state does not match' >&2
    exit 1
fi

tag_sha=$(gh api "repos/$GITHUB_REPOSITORY/git/ref/tags/$GITHUB_REF_NAME" --jq '.object.sha')
if [[ "$tag_sha" != "$GITHUB_SHA" ]]; then
    echo 'Release tag does not point to the workflow commit' >&2
    exit 1
fi
