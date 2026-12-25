module.exports = {
  branches: ["main"],
  plugins: [
    require.resolve("@semantic-release/commit-analyzer"),
    require.resolve("@semantic-release/release-notes-generator"),
    require.resolve("@semantic-release/changelog"),
    [require.resolve("@semantic-release/github"), {
      successComment: false, failComment: false, failTitle: false,
      releasedLabels: false,
      assets: ["CHANGELOG.md", "reports/*.spdx.json", "reports/*.ref"]
    }]
  ]
};
