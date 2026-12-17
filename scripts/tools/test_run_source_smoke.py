"""源码烟测只接受成功进程、完整主流程和干净的错误日志。"""

from pathlib import Path
import sys
import unittest

sys.path.insert(0, str(Path(__file__).resolve().parent))
from run_source_smoke import check_result


SUCCESS = [
    "SMOKE_RUN runtime exported=false exec=E:/Godot 4.3/Godot.exe",
    "SMOKE_RUN settlement=pass m=12",
    "SMOKE_RUN route_nodes=24 floor2_variant=robot healed_at_rest=true",
    "SMOKE_RUN restart currency=99 health=30",
    "SMOKE_RUN PASS",
]


class SourceSmokeCase(unittest.TestCase):
    def test_complete_flow(self):
        self.assertEqual(0, check_result(0, "\r\n".join(SUCCESS), ""))

    def test_missing_or_incorrect_milestone(self):
        for index, line in enumerate(SUCCESS):
            with self.subTest(missing=line):
                partial = SUCCESS[:index] + SUCCESS[index + 1:]
                self.assertNotEqual(0, check_result(0, "\n".join(partial), line))
        output = "\n".join(SUCCESS)
        for correct, wrong in (("exported=false", "exported=true"), ("m=12", "m=0"),
                               ("route_nodes=24", "route_nodes=240"), ("health=30", "health=300"),
                               ("PASS", "PASSING")):
            with self.subTest(wrong=wrong):
                self.assertNotEqual(0, check_result(0, output.replace(correct, wrong), ""))

    def test_exit_and_errors_override_pass(self):
        output = "\n".join(SUCCESS)
        self.assertEqual(17, check_result(17, output, ""))
        for error in ("ERROR: broken", "SCRIPT ERROR: Invalid call", "SMOKE_RUN FAIL: route"):
            with self.subTest(error=error):
                self.assertNotEqual(0, check_result(0, output, error))
                self.assertNotEqual(0, check_result(0, error + "\n" + output, ""))
