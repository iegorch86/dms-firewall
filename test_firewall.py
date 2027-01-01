import subprocess
import unittest
from unittest.mock import Mock, patch

import firewall


class Changes(unittest.TestCase):
    def test_runtime_is_default_for_explicit_runtime_editor(self):
        self.assertEqual(firewall.command("add-port", "public", "runtime", "8080/tcp"),
                         ["/usr/bin/firewall-cmd", "--zone=public", "--add-port=8080/tcp"])

    def test_changed_rule_only_is_saved(self):
        self.assertEqual(firewall.command("remove-service", "home", "permanent", "mdns"),
                         ["/usr/bin/firewall-cmd", "--permanent", "--zone=home", "--remove-service=mdns"])

    def test_disable_requires_fixed_polkit_target(self):
        for action in ("start", "stop", "disable", "enable"):
            with self.subTest(action=action):
                expected = ["/usr/bin/pkexec", "/usr/bin/systemctl", action]
                if action in ("disable", "enable"):
                    expected.append("--now")
                self.assertEqual(firewall.command(action), expected + ["firewalld.service"])

    def test_default_zone_and_reload_are_distinct(self):
        self.assertEqual(firewall.command("default", "work"), ["/usr/bin/firewall-cmd", "--set-default-zone=work"])
        self.assertEqual(firewall.command("reload"), ["/usr/bin/firewall-cmd", "--reload"])

    def test_valid_boundaries(self):
        for spec in ("1/udp", "65535/tcp", "1000-1024/udp"):
            self.assertEqual(firewall.command("remove-port", "public", "runtime", spec)[-1],
                             "--remove-port=" + spec)

    @patch("firewall.subprocess.run")
    def test_invalid_input_never_reaches_process(self, run):
        for value in ("", "65536/tcp", "0/udp", "13-1/tcp", "3-70000/tcp",
                      "22/icmp", "80/tcp --reload", "22/tcp\n", "1;echo"):
            self.assertIn("error", firewall.apply(["add-port", "home", "runtime", value]))
        for args in (["add-service", "home", "runtime", "--reload"],
                     ["add-service", "../public", "runtime", "ssh"],
                     ["disable", "other", "", ""], ["reload", "", "", "x"],
                     ["add-service", "public", "both", "ssh"], ["other", "", "", ""]):
            self.assertIn("error", firewall.apply(args))
        run.assert_not_called()

    @patch("firewall.subprocess.run")
    def test_cancel_and_timeout_are_not_success(self, run):
        run.return_value = subprocess.CompletedProcess([], 126, stdout="", stderr="Cancelled")
        self.assertEqual(firewall.apply(["stop", "", "", ""]), {"error": "Cancelled"})
        run.side_effect = subprocess.TimeoutExpired("systemctl", 310)
        self.assertIn("error", firewall.apply(["stop", "", "", ""]))

    @patch("firewall.subprocess.run")
    def test_success_does_not_reload_or_save_other_rules(self, run):
        run.return_value = subprocess.CompletedProcess([], 0)
        self.assertEqual(firewall.apply(["add-service", "work", "runtime", "ssh"]), {"success": True})
        run.assert_called_once()
        self.assertEqual(run.call_args.args[0], ["/usr/bin/firewall-cmd", "--zone=work", "--add-service=ssh"])


class Reading(unittest.TestCase):
    def test_normalize_optional_properties(self):
        self.assertEqual(firewall.rules({}), {"services": [], "ports": []})
        self.assertEqual(firewall.rules({"services": ["ssh", "mdns"], "ports": [("53", "udp")]}),
                         {"services": ["mdns", "ssh"], "ports": ["53/udp"]})

    def test_failed_unit_and_live_failed_daemon_have_different_controls(self):
        for owned, action in [(False, "start"), (True, "stop")]:
            with self.subTest(owned=owned):
                bus, dbus = Mock(), Mock()
                bus.name_has_owner.return_value = owned
                dbus.Interface.return_value.GetUnitFileState.return_value = "enabled"
                dbus.Interface.return_value.Get.return_value = "failed"
                with patch.dict("sys.modules", {"dbus": dbus}):
                    result = firewall.snapshot(bus)
                self.assertEqual(result["state"], "failed")
                self.assertEqual(result["serviceAction"], action)

    def test_reading_stopped_service_cannot_activate_it(self):
        bus = Mock()
        bus.name_has_owner.return_value = False
        dbus = Mock()
        dbus.Interface.return_value.GetUnitFileState.return_value = "disabled"
        dbus.Interface.return_value.Get.return_value = "inactive"
        with patch.dict("sys.modules", {"dbus": dbus}):
            self.assertEqual(firewall.snapshot(bus), {"state": "stopped", "boot": "disabled", "serviceAction": "start"})
        bus.get_name_owner.assert_not_called()
        self.assertTrue(all(c.args[0] == "org.freedesktop.systemd1" for c in bus.get_object.call_args_list))


if __name__ == "__main__":
    unittest.main()
