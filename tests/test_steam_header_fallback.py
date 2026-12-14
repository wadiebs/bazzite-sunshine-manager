import io
import json
import os
import tempfile
import unittest
from pathlib import Path
from unittest import mock

from PIL import Image

from common import images


class SteamHeaderFallbackTests(unittest.TestCase):
    def test_banner_keeps_aspect_ratio_and_is_portrait(self):
        with tempfile.TemporaryDirectory() as temp:
            root = Path(temp)
            src = root / "header.png"
            dst = root / "cover.png"
            banner = Image.new("RGB", (460, 215), (0, 0, 0))
            banner.paste((255, 0, 0), (0, 0, 230, 215))
            banner.paste((0, 0, 255), (230, 0, 460, 215))
            banner.save(src)

            self.assertTrue(images.banner_to_600x900_png(str(src), str(dst)))

            cover = Image.open(dst).convert("RGB")
            self.assertEqual(cover.size, (600, 900))
            # Banner occupies the middle band (280px tall) and is not stretched:
            # the red/blue split stays at the horizontal centre of the banner.
            self.assertGreater(cover.getpixel((150, 450))[0], 200)
            self.assertGreater(cover.getpixel((450, 450))[2], 200)

    def test_returns_empty_when_steam_has_no_header(self):
        with tempfile.TemporaryDirectory() as temp:
            payload = json.dumps({"4612690": {"success": False}}).encode()
            fake_resp = mock.MagicMock()
            fake_resp.__enter__.return_value = io.BytesIO(payload)
            with mock.patch.object(images.urllib.request, "urlopen", return_value=fake_resp):
                self.assertEqual(images.steam_header_fallback_to_png(4612690, temp), "")
            self.assertEqual(os.listdir(temp), [])


if __name__ == "__main__":
    unittest.main()
