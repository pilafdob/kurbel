#!/bin/zsh
# Makes build/Kurbel.dmg from the current source, for a GitHub release.
# It is signed ad hoc: a signature with an Apple Development certificate would show its owner's email address to everyone.
# So macOS blocks the first start, until the user allows it in System Settings > Privacy & Security.
# Compiled programs remember the folder they were built in, so it is built in one that says nothing about the user.
set -euo pipefail
cd "${0:a:h}/.."; out=$PWD/build; work=/private/tmp/kurbel-dmg
mkdir -p $out $work; rsync -a --delete --exclude .build-app Sources Tests App scripts plugin .claude-plugin Package.swift $work/
(cd $work; KURBEL_IDENTITY=- scripts/app.sh --stage-only)
app=$work/.build-app/Kurbel.app
! grep -rlaE "/Users/$USER|$(id -F | awk '{print $NF}')|@icloud|@gmail" $app || { echo "The app contains private details."; exit 1 }
[[ $(codesign -dvv $app 2>&1) != *Authority=* ]] || { echo "The app is signed with a certificate."; exit 1 }
rm -rf $work/disk $out/Kurbel.dmg; mkdir $work/disk; ditto $app $work/disk/Kurbel.app; ln -s /Applications $work/disk/Applications
hdiutil create -quiet -volname Kurbel -srcfolder $work/disk -format UDZO $out/Kurbel.dmg
echo "$out/Kurbel.dmg $(du -h $out/Kurbel.dmg | cut -f1)"
