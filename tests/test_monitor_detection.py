import json
import os
import unittest
from subprocess import CompletedProcess
from unittest.mock import patch

from bootstrap.cli import detect_monitor_content


class MonitorDetectionTests(unittest.TestCase):
    @patch("bootstrap.cli.shutil.which", return_value="/usr/bin/hyprctl")
    @patch("bootstrap.cli.subprocess.run")
    def test_oled_profile_follows_the_display_and_only_applies_when_alone(self, run, _which):
        oled = {
            "description": "Microstep MAG 341C OLED 0x01010101", "name": "DP-2",
            "width": 3440, "height": 1440, "refreshRate": 174.96, "x": 0, "y": 0, "scale": 1,
        }
        other = dict(oled, description="Other display", name="HDMI-A-1")
        run.return_value.stdout = json.dumps([oled, {"disabled": True}])
        profile = detect_monitor_content({"HYPRLAND_INSTANCE_SIGNATURE": "test"})
        self.assertIn('bitdepth = 10', profile)
        self.assertIn('r[3-3] w[t1]', profile)
        self.assertIn('r[4-4] w[t1]', profile)
        run.return_value.stdout = json.dumps([other, oled])
        generic = detect_monitor_content({"HYPRLAND_INSTANCE_SIGNATURE": "test"})
        self.assertNotIn("ultrawide_oled", generic)
        self.assertIn('output = "DP-2"', generic)
        self.assertIn('output = "HDMI-A-1"', generic)

    @patch("bootstrap.cli.shutil.which", return_value="/usr/bin/hyprctl")
    @patch("bootstrap.cli.subprocess.run")
    def test_renders_current_monitor_geometry(self, run, _which):
        run.return_value = CompletedProcess(
            ("hyprctl",),
            0,
            json.dumps([{"name": "DP-1", "width": 3440, "height": 1440, "refreshRate": 174.96, "x": 0, "y": 0, "scale": 1.0}]),
        )
        with patch.dict(os.environ, {"HYPRLAND_INSTANCE_SIGNATURE": "test"}):
            content = detect_monitor_content()

        self.assertIn('output = "DP-1"', content)
        self.assertIn('3440x1440@174.96', content)
        self.assertIn('position = "0x0", scale = 1 })', content)
        # Omarchy 4.6 sets GDK_SCALE and saves the panel's scale in its own state.
        self.assertNotIn("omarchy_monitor_scale", content)
        self.assertNotIn("GDK_SCALE", content)

    @patch("bootstrap.cli.shutil.which", return_value="/usr/bin/hyprctl")
    @patch("bootstrap.cli.subprocess.run")
    def test_rejects_monitor_name_injection(self, run, _which):
        run.return_value = CompletedProcess(
            ("hyprctl",),
            0,
            json.dumps([{"name": 'DP-1";bad', "width": 1, "height": 1, "refreshRate": 60, "x": 0, "y": 0, "scale": 1}]),
        )
        with patch.dict(os.environ, {"HYPRLAND_INSTANCE_SIGNATURE": "test"}):
            with self.assertRaisesRegex(Exception, "unsafe monitor name"):
                detect_monitor_content()


if __name__ == "__main__":
    unittest.main()
