const plugins = [
  "@semantic-release/commit-analyzer",
  "@semantic-release/release-notes-generator",
  [
    "@semantic-release/changelog",
    {
      changelogFile: "CHANGELOG.md",
    },
  ],
  [
    "@semantic-release/git",
    {
      assets: [
        "CHANGELOG.md",
        "progress.md",
        "readme.md",
        "build.zig.zon",
      ],
      message:
        "chore(release): ${nextRelease.version} [skip ci]\n\n${nextRelease.notes}",
    },
  ],
];

if (process.env.GITHUB_TOKEN || process.env.GH_TOKEN) {
  plugins.push("@semantic-release/github");
}

module.exports = {
  branches: ["main"],
  repositoryUrl: process.env.SEMANTIC_RELEASE_REPOSITORY_URL,
  plugins,
};
