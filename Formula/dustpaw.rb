class Dustpaw < Formula
  desc "See how your Mac is doing and clean it up safely, with a fluffy blue cat"
  homepage "https://github.com/MartinMrnn/dustpaw"
  # No revision: this line changes in the release pull request, before the tag exists.
  url "https://github.com/MartinMrnn/dustpaw.git", tag: "v1.11.0"
  license "GPL-3.0-only"

  depends_on arch: :arm64
  depends_on macos: :sonoma
  depends_on "mole"

  def install
    # Homebrew already builds in a sandbox, and Swift cannot start its own inside it.
    inreplace "build.sh", "swift build", "swift build --disable-sandbox"
    system "./build.sh"
    prefix.install "Dustpaw.app"
  end
end
