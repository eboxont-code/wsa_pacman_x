# WSA PacMan Master Task Register

This file is the single project task register. Keep it concise, current and evidence-based. A task is not complete because code was drafted or a build compiled; use the verification notes below.

## Completed in the repository

- [x] **Windows prerequisite repair for existing WSA.** The prerequisite preflight now runs before the existing-WSA early exit. Windows features are checked and repaired without uninstalling or replacing existing WSA. [PR #24](https://github.com/eboxont-code/wsa_pacman_x/pull/24); Windows build #273 passed.
- [x] **XAPK expansion copy reliability.** Check ADB push and remote placement exit codes, quote remote shell paths, and report a copy failure instead of reporting a false success. [PR #14](https://github.com/eboxont-code/wsa_pacman_x/pull/14); targeted tests and Windows build passed.
- [x] **APK/ADB recovery flow.** Direct APK opens can start WSA, connection failures are classified and displayed, unique WSA endpoints can be selected from ADB metadata, Settings and Developer options can be opened, and installation waits for a connected device and ready package metadata. Covered by focused unit tests and previously successful Windows CI runs; this cleanup change consolidates the dependent feature branches.
- [x] **Prerequisite automation requirements.** Full Windows, firmware, model identification, restart/resume, manufacturer support and data-protection specification added in [docs/WSA_PREREQUISITE_AUTOMATION_SPEC.md](docs/WSA_PREREQUISITE_AUTOMATION_SPEC.md). [PR #25](https://github.com/eboxont-code/wsa_pacman_x/pull/25).
- [x] **Scoped PacMan uninstaller.** Add a readable Start-menu uninstall shortcut and remove only PacMan-owned files and this user's PacMan settings folders. The separate WSA runtime and Android data are excluded. A live install/uninstall test is still required on a Windows PC.
- [x] **Repository CI and documentation housekeeping.** Run the complete Flutter test suite, build on pushes and pull requests to `main`, align the displayed/package/installer versions, remove the unused Flutter counter-test scaffold, and add contribution/security/repository-structure guidance.
- [x] **Post-install launch option and version audit.** Add a preselected `Launch WSA PacMan` checkbox to the installer Finish page, guard the launch against a missing installed executable, and align the native Windows file/product version with the package/app/installer version. CI validates the launch entry and native version metadata.

## Priority 0 — Universal Android app and VPN compatibility

- [x] **Provider-neutral VPN discovery and launch.** Query Android Package Manager for the standard `android.net.VpnService` action, list discovered packages, launch their own Android UI and open Android VPN settings without provider-specific code.
- [x] **Package-parameterised app diagnostics.** Capture Android/ABI details, installed package metadata, service declarations, the base APK manifest, VPN-service discovery and package-filtered process logs. Reports are read-only, local, sanitised and bounded; temporary APK copies are cleaned up.
- [x] **Read-only VPN consent health check.** For discovered providers, capture provider/dialog UIDs, the CONTROL_VPN permission, ACTIVATE_VPN AppOp state, current user, VPN manager state, user/device-policy restrictions, and focused AppOps/consent logs. Treat different provider/dialog UIDs as normal; flag only observed package/UID verification exceptions. No permission or policy changes are made.
- [x] Correlate the user's 20 December 2026 WSA reports. The WSA image is Android 13 / SDK 33, build `2407.40000.4.0`. X-VPN 208.6.2 declares and is discovered with a standard `VpnService`; its report confirms `no_config_vpn` and an AppOps package/UID exception for `com.security.xvpn.z35kb` under caller UID 10026 (`com.android.vpndialogs`). This blocks the consent hand-off before the provider tunnel is reached. MystNodes 5.2.2's inspected base APK does not declare a standard `VpnService`, and the device-wide service query lists X-VPN only. Its retained log excerpt includes recent X-VPN events, so those events must not be attributed to MystNodes without an exact package match.
- [x] Improve provider-neutral report wording so it gives an explicit blocked-consent outcome, explains why `DISALLOW_CONFIG_VPN` prevents the standard consent dialog from proceeding, describes `ACTIVATE_VPN: ignore` as not pre-authorized rather than a standalone fault, and confirms whether the selected package is present in the device-wide VPN-service query.
- [x] Make AppOps exception attribution package-specific because Android's existing log buffer is intentionally not cleared; an exception for a different recently tested provider must not appear as the selected package's failure.
- [ ] Identify the source of `no_config_vpn` on the WSA image and determine whether Microsoft/WSA provides a supported remediation. Earlier diagnostics report no device/profile owners and no device-policy local/global restriction, so do not attribute this flag to an ordinary device-owner policy without further evidence.
- [ ] Establish why the installed WSA consent path produces an AppOps caller/package identity mismatch. Do not change package ownership, manually grant `ACTIVATE_VPN`, clear restrictions, replace the system consent APK, root WSA or bypass the Android consent screen.
- [ ] After a supported WSA remediation is identified, retest X-VPN and another genuine `VpnService` provider through first-use consent, connect, disconnect and WSA restart. MystNodes remains a separate vendor compatibility case because its installed APK does not currently expose the standard VPN service.
- [x] Add a narrowly validated, read-only capture path for the installed `com.android.vpndialogs` system APK. Parse its manifest with bundled AAPT2, collect Package Manager signing-related metadata and the Android build fingerprint, and delete temporary copies.
- [ ] Validate the system APK capture on the actual WSA image. Confirm the installed manifest and obtain an independently verifiable signing-certificate identity where available before assigning root cause.

- [ ] Validate the diagnostic action with at least two independent VPN providers on the user's WSA installation. Confirm package filtering, base/split APK limitations, redaction and temporary-file cleanup.
- [ ] Add a PacMan installed-app view for user-installed Android packages, with the same package-parameterised Diagnose action used by VPN providers. Keep system packages accessible through Android Manage Applications.
- [ ] Test at least two independent Android VPN implementations on real WSA: discovery, first-use consent, connect/disconnect, WSA restart and provider switching.
- [ ] Distinguish query unsupported, query failed, no matching service and service found. Never infer that an app is a VPN provider from its name or a permission prompt.
- [ ] Verify provider-specific split tunnelling and Android Always-on/lockdown guidance without recommending the same configuration for every app.
- [ ] Keep the app diagnostics package-driven; no hard-coded vendor package names, vendor log filters or vendor-specific messages in the core VPN screen.

## Compatibility case study — MystNodes (non-blocking)

- [x] Preserve the previous MystNodes investigation as a separate case study in [docs/MYSTNODES_WSA_COMPATIBILITY_PLAN.md](docs/MYSTNODES_WSA_COMPATIBILITY_PLAN.md). Its read-only reports found that the installed MystNodes 5.2.2 base APK did not declare a standard Android VPN service, and identified separate WSA VPN-consent/restriction questions.
- [x] Keep the vendor-specific diagnostics and security investigation out of the general VPN management UI and generic diagnostic code.
- [ ] Vendor confirmation or a vendor-signed correction may resolve MystNodes compatibility, but this is an optional provider-specific follow-up, not a release blocker for universal PacMan functionality.
- [ ] Never bypass Android VPN consent, change AppOps/user restrictions, modify/re-sign an app APK or change WSA/Windows networking as a generic compatibility workaround.

## Priority 0 — WSA setup safety and recovery

- [ ] Complete manufacturer, model, baseboard, BIOS/UEFI and CPU inventory; handle missing and ambiguous information without guessing.
- [ ] Add structured prerequisite status reporting: Ready, Repairing, Restart required, Needs your attention and Blocked.
- [ ] Expand prerequisite regression coverage for disabled, pending, unknown and failed Windows features; UAC cancellation; servicing failures; restart continuation; and existing WSA data preservation.
- [ ] Add manufacturer-specific firmware instructions using reliable official documentation. Do not invent a universal firmware-setting interface.
- [ ] Investigate vendor-specific firmware automation only where the manufacturer has an official documented interface for the exact supported model/firmware. Require user confirmation, narrow changes to the virtualization setting, and verify by read-back.
- [ ] Verify the post-restart continuation on real Windows systems and ensure it cannot loop, duplicate itself or claim success before all hard requirements pass.
- [ ] Keep WSA Developer mode, Android USB debugging and first-time ADB authorization as separate user-controlled requirements.

## Priority 1 — Application reliability and usability

- [x] **WSA ADB offline recovery and visible connection diagnostics.** When ADB identifies a WSA transport as `offline`, PacMan now attempts an explicit disconnect/reconnect instead of waiting indefinitely; the WSA page displays the actual ADB error and offers direct WSA Settings and Retry actions. Focused tests cover reconnect policy. Live validation on the user's WSA machine remains required.
- [ ] Perform a real WSA smoke test for direct APK install, XAPK expansion files, upgrades, downgrades, endpoint detection and recovery after ADB reconnect.
- [ ] Add post-install actions: **Open app** and **Create desktop shortcut** for an installed Android app.
- [ ] Verify notification-area hide/restore behaviour on supported Windows builds, including Explorer restarting and an unavailable tray icon.
- [ ] Verify the ADB endpoint discovery does not adopt a phone or unrelated emulator and does not guess when multiple WSA instances are ambiguous.
- [ ] Keep diagnostics concise and local by default. Never log passwords, firmware credentials, recovery keys or authentication tokens.
- [x] **Generic Android VPN management.** Discover Android services declaring `android.net.VpnService`, list their packages, launch the selected provider app and open Android VPN settings with a fallback. This feature is WSA/Android-only; Windows desktop VPN support is out of scope. [PR #29](https://github.com/eboxont-code/wsa_pacman_x/pull/29); all tests and Windows packaging passed in [build #311](https://github.com/eboxont-code/wsa_pacman_x/actions/runs/42829022549).
- [ ] Verify provider discovery, launch and Android-only VPN settings on a real WSA installation; confirm Always-on VPN and Block connections without VPN cover all Android apps while leaving Windows traffic untouched.
- [ ] Add an accurate VPN service status indicator only if a stable Android system signal can be verified across supported WSA builds. Do not infer tunnel state from app launch.
- [ ] Add provider labels/icons from Android metadata if the retrieval method is tested and reliable.
- [ ] Add clear recovery guidance for VPN providers that install but cannot connect under a particular WSA networking mode; do not silently toggle Local network access or Windows networking.

## Priority 2 — Release readiness

- [ ] Run the full GitHub Actions workflow on the final release candidate; confirm all tests, PowerShell validation, Windows build, portable packaging and installer compilation pass.
- [ ] Test installer upgrade and uninstall on a real Windows PC. Confirm the PacMan folder and PacMan settings are removed while `%ProgramData%\WSABuilds`, WSA registration, Android apps and Android data remain intact.
- [ ] Test the installer and portable package on supported Windows 10/11 x64 and Windows 11 ARM64 hardware where available.
- [ ] Verify package, app and installer versions match before every release.
- [ ] Publish permanent release notes and binaries only after live installation, upgrade and uninstall checks pass.

## Acceptance rule

Never close a task on compile success alone when runtime behaviour matters. Record the build/test run and any required real-device or real-Windows validation. Preserve existing WSA registrations and Android user data unless the user explicitly asks for a separate removal operation.
