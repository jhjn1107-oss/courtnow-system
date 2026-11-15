import subprocess
import unittest
from unittest.mock import patch

from usb_camera import UsbCamera


def result(output='', code=0):
    return subprocess.CompletedProcess([], code, output, '')


class UsbCameraTests(unittest.TestCase):
    @patch('usb_camera.find_adb', return_value='adb.exe')
    def test_replug_restores_missing_mapping(self, _):
        camera = UsbCamera(lambda message: None)
        responses = [result('List of devices attached\ntablet device product:test'), result('tablet'),
                     result(), result(), result(),
                     result('List of devices attached\ntablet device'), result('tablet'),
                     result(), result()]
        with patch.object(camera, 'run', side_effect=responses) as run:
            camera.poll()
            camera.poll()
        mappings = [call for call in run.call_args_list
                    if call.args[-3:] == ('reverse', 'tcp:8765', 'tcp:8765')]
        self.assertEqual(len(mappings), 2)

    @patch('usb_camera.find_adb', return_value='adb.exe')
    def test_existing_mapping_is_preserved(self, _):
        camera = UsbCamera(lambda message: None)
        with patch.object(camera, 'run', side_effect=[result('tablet device'), result('tablet'),
                          result('UsbFfs tcp:8765 tcp:8765\n'), result()]) as run:
            camera.poll()
        self.assertEqual(run.call_count, 4)

    @patch('usb_camera.find_adb', return_value='adb.exe')
    def test_app_opens_once_and_reopens_after_replug(self, _):
        camera = UsbCamera(lambda message: None)
        connected = [result('tablet device'), result('tablet'),
                     result('UsbFfs tcp:8765 tcp:8765\n')]
        responses = (connected + [result()] + connected +
                     [result(), result(code=1)] + connected + [result()])
        with patch.object(camera, 'run', side_effect=responses) as run:
            for _ in range(4):
                camera.poll()
        launches = [call for call in run.call_args_list if 'start' in call.args]
        self.assertEqual(len(launches), 2)
        self.assertEqual(camera.active_serial, 'tablet')

    @patch('usb_camera.find_adb', return_value='adb.exe')
    def test_no_usb_device_does_not_forward(self, _):
        camera = UsbCamera(lambda message: None)
        with patch.object(camera, 'run', side_effect=[result('wifi device'), result(code=1)]) as run:
            camera.poll()
        self.assertEqual(run.call_count, 2)

    @patch('usb_camera.find_adb', return_value=None)
    def test_missing_adb_is_nonfatal_and_logged_once(self, _):
        messages = []
        camera = UsbCamera(messages.append)
        camera.poll()
        camera.poll()
        self.assertEqual(len(messages), 1)

    @patch('usb_camera.find_adb', return_value='adb.exe')
    def test_timeout_is_nonfatal(self, _):
        camera = UsbCamera(lambda message: None)
        with patch.object(camera, 'run', side_effect=subprocess.TimeoutExpired('adb', 4)):
            camera.poll()
        self.assertIn('timed out', camera.last_status)


if __name__ == '__main__':
    unittest.main()
