## GitHub flow
- Project: dustpaw
- Tests: `CLT=/Library/Developer/CommandLineTools; SDKROOT=$CLT/SDKs/MacOSX26.sdk swift test -Xswiftc -plugin-path -Xswiftc $CLT/usr/lib/swift/host/plugins/testing`
- Version: `build.sh` (`CFBundleShortVersionString`) and `Formula/dustpaw.rb` (`tag`)
- Release file: `install.sh` downloads `Dustpaw.zip` from the latest release, so each release needs it from its first minute. Before `gh release create`, on `main` up to date and on a Mac with Apple silicon: `./build.sh && ditto -c -k --norsrc --keepParent Dustpaw.app Dustpaw.zip`. Then add `Dustpaw.zip` at the end of `gh release create`.

Tracking goes through the github-flow skill: capture, start #N, ship, release vX.Y.Z.
