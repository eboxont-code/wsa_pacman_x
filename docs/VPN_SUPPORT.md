# Generic Android VPN support in WSA PacMan

## Goal

Manage compatible Android VPN applications inside Windows Subsystem for Android (WSA) through WSA PacMan. Discovery, launch and diagnostics are package-driven and contain no provider-specific code.

## Implemented

- Open Android's VPN settings with the explicit `com.android.settings/.Settings$VpnSettingsActivity` component. Do not use the implicit `android.settings.VPN_SETTINGS` intent in WSA because its host integration can redirect the launch to Windows Settings. If the VPN page is unavailable, fall back only to the explicit main Android Settings activity.
- Discover Android services registered for the `android.net.VpnService` intent using Package Manager.
- Group discovered service components by package and list the matching package names in PacMan's WSA management page.
- Launch a selected provider's Android launcher activity through the existing ADB connection.
- Leave provider login, configuration, first-use consent, connect/disconnect controls and tunnel lifecycle inside the provider app and Android.
- Display discovery and launch failures without representing an app launch as proof that a VPN is connected.
- Capture a sanitised, read-only diagnostic report for a selected discovered VPN app. The package name is validated; package metadata, service declarations, app exit history and relevant logs are captured locally. A temporary copy of the installed base APK is used for AAPT2 manifest inspection and deleted afterwards.

The discovery command is:

```sh
cmd package query-services --brief --components -a android.net.VpnService
```

PacMan parses strict Android component names and validates package names again before constructing an ADB shell command.

## Platform model

- Android VPN apps normally implement Android's `VpnService` API and declare a service protected by `android.permission.BIND_VPN_SERVICE` with the `android.net.VpnService` intent action. See the [Android VPN guide](https://developer.android.com/develop/connectivity/vpn) and [VpnService API](https://developer.android.com/reference/android/net/VpnService).
- The provider app owns account credentials, protocols, gateway selection, tunnel lifecycle and its own notifications.
- Android owns the first-use VPN consent dialog and system VPN settings. The VPN app calls `VpnService.prepare()` to request consent; PacMan cannot grant this on the app's behalf.
- Android allows one prepared/active VPN service per Android user/profile. Starting another provider is controlled by Android and may replace the previously selected VPN.
- VPN apps may configure per-app routing. PacMan does not override a provider's allowed/disallowed application lists.
- WSA VPN compatibility varies by provider, Android image and networking mode.

## Scope

This feature controls Android VPN apps and Android app traffic inside WSA only. It does not create a VPN tunnel, provide a VPN service, tunnel Windows desktop traffic, install Windows VPN drivers, alter Windows routes or control host-wide Windows VPN software. Host-wide VPN support is out of scope.

## Safety

1. Never request or store VPN usernames, passwords, private keys, certificates or provider tokens.
2. Never approve Android VPN consent on the user's behalf.
3. Never silently disconnect or replace another active VPN, or silently enable Always-on VPN or Block connections without VPN. Users choose these Android controls themselves.
4. Do not silently change WSA Local network access, Windows firewall, Windows routes, DNS or host VPN configuration.
5. A successful settings launch or provider-app launch does not prove a tunnel is connected. The initial UI deliberately does not display a connected state.
6. Explain that Windows desktop traffic is outside the Android VPN tunnel.
7. Treat a service declaration as a discovery signal, not a guarantee that every provider feature works under WSA.
8. Validate package names before embedding them in shell commands.

## VPN consent health check

For a package discovered as an Android VpnService, the **Diagnose** report also captures read-only consent-path evidence: the provider and com.android.vpndialogs package UIDs, the consent package's identity/permission metadata, the CONTROL_VPN grant, the provider's ACTIVATE_VPN AppOp state, current user and VPN manager state, user/device-policy restriction context, and focused AppOps/VPN logs.

The provider and consent-dialog packages normally have different UIDs. That difference alone is expected and is not diagnosed as a fault. PacMan flags an actual package/UID verification exception from the logs and compares the reported caller UID with the two package identities captured in the same run. If no_config_vpn is present, the report records it separately because Android's consent activity checks that restriction; the restriction's source still needs attribution.

### Interpreting a blocked consent result

A VPN app can be correctly installed and discovered while still being unable to connect because Android never grants the first-use consent result. On the standard Android consent implementation, `VpnDialogs.ConfirmDialog` checks `UserManager.DISALLOW_CONFIG_VPN` and exits rather than presenting the approval UI when that restriction is active. The PacMan report therefore treats `no_config_vpn` as a consent blocker, not as a provider tunnel error. The restriction's source must be identified before anyone considers changing it.

A log such as `Bad call made by uid 10026. Package "com.example.vpn" does not belong to uid 10026` is a separate system-side AppOps identity failure when the same-run package metadata confirms that UID 10026 belongs to `com.android.vpndialogs` and the provider has another UID. This occurs during Android's consent/pre-consent check, before the provider can establish a tunnel.

`ACTIVATE_VPN: ignore` means the provider is not currently pre-authorized. That state alone is not proof of a defect: Android keeps VPN activation unapproved until the user completes the consent flow. PacMan must not turn this into an automatic AppOps grant.

The installed app's own error page or its decision to close after a cancelled VPN request is downstream behaviour. Retrying, reinstalling the same provider, or clicking an app-specific **OK** button cannot repair a blocked Android system consent flow. First distinguish whether Android discovers the selected package as a real `VpnService`; then diagnose the shared system consent path.

This remains read-only. The consent check also resolves the installed com.android.vpndialogs APK path, accepts only APKs under standard Android system app partitions, and attempts a temporary local AAPT2 manifest inspection. Package Manager signing-related metadata and the Android build fingerprint are captured separately; the signing output is not presented as an independently verified certificate fingerprint. Inaccessible or ambiguous paths remain inconclusive. Temporary copies are deleted. PacMan does not grant permissions, approve consent, clear restrictions, remount system partitions or alter WSA/Windows networking.

## All-Android-app VPN configuration

For a **conventional full-tunnel VPN client**, Android can apply one selected VPN to apps in the WSA Android user. After connecting the provider, users may choose **Always-on VPN** and **Block connections without VPN** if the provider supports and recommends them. Review provider-level split-tunnel or per-app exclusions; PacMan cannot override those routing choices. These controls apply to the WSA Android user only; Windows desktop traffic is outside this VPN.

Some Android apps use VPN-related permissions for purposes other than routing all device traffic. A prompt alone does not establish that Always-on VPN or lockdown is appropriate. Follow the selected app's own documentation before changing system-wide Android VPN options.

## General Android app diagnostics

The WSA page also provides an **Installed Android apps** list populated from Android's third-party package list. It supports package-name filtering and runs the same package-parameterised Diagnose report used for VPN providers. System packages remain accessible through Android's **Manage Applications** screen. The diagnostics are read-only and local; this list does not infer VPN capability from app names or permissions.

## Remaining work and validation

- Verify that the Package Manager query works across supported WSA community images and provide a clear fallback when the command is unavailable.
- Verify discovered service declarations also have the required `BIND_VPN_SERVICE` permission where Android exposes that metadata safely.

- Add provider display names and icons only through a reliable Android metadata source.
- Test at least two independent VPN implementations on a real WSA installation, including first-use consent, connect, disconnect, WSA restart and provider switching.
- Test app diagnostics against both a VPN-capable app and an ordinary Android app; verify package filtering, redaction, manifest-inspection uncertainty and temporary-file cleanup.
- Test WSA networking-mode interactions and record provider-specific compatibility limitations.
- Verify from WSA that the explicit VPN Settings activity opens inside Android and never launches Windows Settings; verify the Android Settings fallback on images without that activity.
- Add a Connected/Disconnected/Unknown indicator only after the underlying Android system signal is validated on supported WSA builds. Never infer active tunnel state from a running app or a successful launch command.

## Acceptance criteria

- Compatible Android VPN apps installed in WSA can be discovered and opened from PacMan without provider-specific code.
- Android shows and controls the normal VPN consent flow.
- Provider apps own login, configuration and connection state.
- PacMan does not claim Windows desktop traffic is protected.
- PacMan does not collect credentials or change network/security settings.
- Discovery, launch and fallback behaviour are covered by tests and real WSA validation.
