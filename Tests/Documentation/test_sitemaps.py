"""Check that the GitHub Pages sitemaps list the same canonical URLs."""

from pathlib import Path
import unittest
from urllib.parse import urlsplit
from xml.etree import ElementTree


SITE = Path(__file__).resolve().parents[2] / "docs" / "site"
SITEMAP_NS = {"sm": "http://www.sitemaps.org/schemas/sitemap/0.9"}


class SitemapTests(unittest.TestCase):
    def test_text_and_xml_list_the_same_urls(self):
        xml = ElementTree.parse(SITE / "sitemap.xml")
        xml_urls = [loc.text for loc in xml.findall("sm:url/sm:loc", SITEMAP_NS)]
        text_urls = (SITE / "sitemap.txt").read_text(encoding="utf-8").splitlines()

        self.assertTrue(text_urls, "The sitemap must not be empty")
        self.assertCountEqual(xml_urls, text_urls, "Update both sitemaps when URLs change")
        self.assertEqual(len(text_urls), len(set(text_urls)), "Duplicate sitemap URLs")

        for url in text_urls:
            with self.subTest(url=url):
                self.assertFalse(any(char.isspace() for char in url))
                parsed = urlsplit(url)
                self.assertEqual(parsed.scheme, "https")
                self.assertEqual(parsed.netloc, "smcnab1.github.io")
                self.assertTrue(parsed.path.startswith("/pokelet/"))
                self.assertFalse(parsed.query or parsed.fragment)
