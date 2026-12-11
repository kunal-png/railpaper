#!/bin/bash
# Download counts for every Railpaper release asset (GitHub counts each download).
gh api repos/kunal-png/railpaper/releases --paginate \
  --jq '.[] | .tag_name as $t | .assets[] | "\($t)\t\(.name)\t\(.download_count)"' | column -t -s $'\t'
