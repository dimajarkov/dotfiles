# T3 Code with an Antigravity subscription

**Checked 2026-12-04.**

## Conclusion

For an individual using their own personal Google Account, using a Google AI subscription with T3 Code's documented Antigravity provider is **permitted by Google's published Antigravity terms**, provided the supported integration remains the one T3 documents: Google's **unmodified official Antigravity ACP agent/runtime**, launched through its supported interface. The terms expressly permit wrapping the unmodified Antigravity harness with a third-party UI via ACP. This conclusion is about the documented route, not every possible T3 configuration or a legal guarantee.

It is **not** permission to extract or reuse Antigravity OAuth tokens/entitlements in an unrelated third-party client, modify/bypass the runtime, or turn its harness into a raw model proxy. Google's terms list those as prohibited. T3's setup docs describe a managed CLI/runtime and a T3-mediated browser sign-in—not copying a token into another provider—so on their face they describe the permitted ACP case. Use the supported provider and sign-in flow; do not substitute direct credential reuse or a modified runtime.

## Account and subscription scope

Google says the personal plans apply to **personal Google Accounts**; Workspace subscriptions do not include Antigravity plans or higher limits. A Workspace user may use a starter quota, but Google AI Pro/Ultra require signing in with a personal account. For a Workspace/organization account, Google's Antigravity terms say use through Gemini for business, Google Cloud, or Workspace is governed by the terms accepted/signed by the administrator applicable to that service. T3 separately documents Gemini Enterprise and Agent Platform/Vertex AI sign-in methods. Therefore, don't assume a consumer personal subscription grants business-account access or overrides organization terms/admin controls; confirm the actual account, service, and administrator terms. [Google's account-specific pages](https://antigravity.google/docs/workspace) describe the available alternatives.

## Evidence and limits

- Google's [Antigravity Additional Terms, §6](https://antigravity.google/terms/) distinguish prohibited direct use of Antigravity entitlements/OAuth credentials and runtime modification from expressly permitted use of the unmodified harness through supported interfaces, including ACP wrapping, subagent/tool use, and headless CLI. The terms also say violations may suspend Antigravity access.
- T3 Code's [Antigravity provider guide](https://github.com/pingdotgg/t3code/blob/main/docs/user/providers-antigravity.md) says T3 runs Google's official Antigravity ACP agent in the selected environment with a T3-managed CLI installation and sign-in. It documents Google account, Gemini Enterprise, Gemini API key, and Agent Platform/Vertex AI methods; its Google-account option uses browser sign-in. It does not document asking users to supply or paste an Antigravity OAuth token. This supports the ACP characterization, but the guide alone cannot certify the implementation of every release/build or a locally overridden binary.
- Google's [Plans](https://antigravity.google/docs/plans) says the individual plan page applies to personal accounts and Workspace plans don't include Antigravity plans. Google's [Workspace account guidance](https://antigravity.google/docs/workspace) says personal Google AI Pro/Ultra subscriptions work with a personal account, while Workspace accounts have different options and terms. The [Antigravity terms, opening paragraph](https://antigravity.google/terms/) defer business/Workspace/GCP use to administrator-accepted terms.

This is an interpretation of currently published first-party material, checked on the date above. It does not establish what a specific account's administrator accepted, whether a particular T3 release/configuration follows the guide, or whether Google's terms have since changed; check the linked sources before relying on it.
