# DMS Firewall

Manage firewalld from Dux Modular Shell 2.2 or later. Check the active zone from the bar, edit runtime or permanent rules, and choose which changes trigger alerts.

<p align="center">
  <img src="docs/showcase.webp" width="100%" alt="DMS Firewall cycling through the service overview, LocalSend rules, activity and notification settings">
</p>

<details>
<summary><strong>View individual screenshots</strong></summary>

The management window shows sample network settings. Select a screenshot to view it at full size.

<table>
<tr>
<td align="center" width="50%"><a href="docs/overview.png"><img src="docs/overview.png" width="100%" alt="Service and default zone controls"></a><br><strong>Overview</strong></td>
<td align="center" width="50%"><a href="docs/rules.png"><img src="docs/rules.png" width="100%" alt="LocalSend TCP and UDP port rules"></a><br><strong>Services and ports</strong></td>
</tr>
<tr>
<td align="center"><a href="docs/activity.png"><img src="docs/activity.png" width="100%" alt="Activity and journal controls"></a><br><strong>Activity</strong></td>
<td align="center"><a href="docs/panel-and-settings.png"><img src="docs/panel-and-settings.png" width="100%" alt="Bar popup and alert preferences"></a><br><strong>Panel and settings</strong></td>
</tr>
</table>
</details>

## Install

Tested on Fedora 45 bootc (Zirconium), Niri and DMS 2.2.2. The plugin uses standard DMS components and has no compositor-specific commands. It expects Python 3, pkexec, systemctl and firewall-cmd under `/usr/bin`. The registry entry targets Fedora and Zirconium.

For manual installation, clone this repository and follow the local setup steps below. If you already have a development copy, keep just one installation enabled.

## Open the plugin

In DMS Settings → Plugins, enable **DMS Firewall** and select the gear → **Manage firewall**. To use the shield, edit your preferred bar in DMS, add **DMS Firewall** to a section, then click the shield. **Show the bar widget** controls visibility after placement. The settings gear and IPC still work when the shield is hidden.

```sh
dms ipc call firewallGui status
dms ipc call firewallGui open
```

**Overview** shows the service state, startup policy, active zones, assigned interfaces or sources, and default zone. The default applies to unassigned connections. Changing it affects both runtime and saved configuration.

**Rules** edits allowed services and explicit TCP or UDP ports or ranges in the selected zone. Other rules, policies, service definitions and zone targets can also allow traffic. Removing one entry does not guarantee a port is closed.

- Runtime changes apply immediately and normally expire on reload or restart.
- Permanent changes edit only the selected saved rule. They apply on reload or restart.
- Reload replaces runtime configuration across all zones. Review other temporary rules first.

**Activity** shows up to 50 recent events in memory and an on-demand view of the last 30 readable firewalld journal entries from this boot. Closing DMS or unloading the plugin clears the in-memory history.

## Authorization and alerts

All write controls show a confirmation before dispatch. Service operations use Polkit via a fixed systemctl command. **Stop now** leaves startup policy unchanged. **Disable and stop** also disables startup. Stopping firewalld can expose listening services, and rule changes can interrupt remote access. Polkit determines when to ask for credentials. A cancelled request is reported as a failure. The plugin never requests or stores a password.

One unprivileged Python process listens for system D-Bus signals. With background monitoring off, the full window still receives live changes while open. The bar otherwise shows the last reading and refreshes when opened. The first check can take several seconds.

In the plugin settings, use the master alert switch or choose individual event types. Desktop notification sounds depend on DMS sound and Do Not Disturb settings. Extra DMS popups are separately selectable. Blocked traffic alerts are off by default and require access to kernel journal entries with matching DROP or REJECT prefixes. At most one alert appears per minute. The plugin does not enable deny logging or change log permissions.

## Local development

Use a host with DMS 2.2, firewalld, systemd, a graphical Polkit agent, pkexec and Python 3 with dbus-python and PyGObject. Alerts use the built-in `dms notify` command. Journal features use journalctl. The Python helper runs on the host. Qt development tools in a Distrobox are optional.

From a fresh checkout with no existing link for this plugin, run the following once. Do not install two copies with the same plugin ID.

```sh
mkdir -p ~/.config/dms/plugins
ln -sT "$PWD" ~/.config/dms/plugins/firewall-gui-plugin
dms ipc call plugin-scan scan
```

Enable the plugin in Settings. For development, use `dms ipc call plugin-scan reload firewallGui` and check `dms ipc call plugin-scan status firewallGui`. DMS may cache nested QML components until the next shell session. To uninstall a local symlink installation, disable the plugin and remove only its symlink.

## Verification

```sh
python3 -m unittest -v
/usr/bin/python3 -I firewall.py read
```

The tests mock command execution. The second command reads the host firewall and prints JSON, which can include local network details. Do not publish the output without reviewing it.

For end-to-end write testing, use an isolated VM with a local console and a snapshot.

1. Check active and default zones against `firewall-cmd --get-active-zones` and `firewall-cmd --get-default-zone`.
2. Cancel a change in the confirmation dialog and verify state is unchanged. Repeat with a dismissed Polkit prompt when offered.
3. Add and remove a temporary test port in an isolated zone. Verify only runtime state changes. Repeat with a saved rule and check that it applies only after a reload. Restore the original saved configuration.
4. Check service stop, start, disable and enable separately. Verify boot behavior after reboot and restore the VM snapshot.
5. Check alerts with the shield hidden, with the master switch off, and with two bars. Verify background monitoring stops when disabled and the manager is closed.

See the [DMS plugin guide](https://duxlabs.dev/docs/dms/plugin-development), [firewall-cmd manual](https://firewalld.org/documentation/man-pages/firewall-cmd.html) and [firewalld D-Bus interface](https://firewalld.org/documentation/man-pages/firewalld.dbus.html).
