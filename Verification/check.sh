#!/bin/sh
# Run from any folder on macOS or Linux with a Swift toolchain.
set -eu
cd "$(dirname "$0")"/../Zhimai.swiftpm
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
swiftc -swift-version 5 Graph.swift Formula.swift Science.swift SwiftBridge.swift Draft.swift LibraryData.swift PlanCore.swift Paper.swift LogicDocument.swift Markdown.swift LogicSource.swift SwiftEmitter.swift MarkdownStore.swift ImportLogic.swift Reasoning.swift ../Verification/main.swift -o "$work/tests"
TEST_EXPORT_DIR="$work" "$work/tests"
for file in UnitVector Sequence Angle Native Zero Escaping All
do
    swiftc -swift-version 5 "$work/$file.swift" -o "$work/$file"
    "$work/$file" > "$work/$file.log"
    echo "Swift OK  $file"
done
grep -q '^length = 1.0$' "$work/UnitVector.log"
grep -q '已推出结论' "$work/Sequence.log"
grep -q 'angle = 36.869' "$work/Angle.log"
grep -q '执行停止' "$work/Zero.log"
if grep -q '执行停止' "$work/All.log"; then exit 1; fi
echo "7 generated Swift programs checked."
swiftc -swift-version 5 Graph.swift Formula.swift Science.swift SwiftBridge.swift Draft.swift LibraryData.swift PlanCore.swift Paper.swift LogicDocument.swift Markdown.swift LogicSource.swift SwiftEmitter.swift MarkdownStore.swift ImportLogic.swift Reasoning.swift GitHubAPI.swift GitHubConfig.swift GitHubLogin.swift PublishFiles.swift ../Verification/GitHubChecks.swift -o "$work/github"
"$work/github"
