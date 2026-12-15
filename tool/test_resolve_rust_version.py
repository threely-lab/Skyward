import unittest

from tool.resolve_rust_version import resolve_version


class ResolveRustVersionTest(unittest.TestCase):
    def test_continues_after_the_highest_rust_tag_across_lines(self):
        self.assertEqual(
            resolve_version(
                '1.0.0.99-rust',
                ['refs/tags/v1.0.3.73-rust'],
                400,
            ),
            '1.0.3.74-test.400-rust',
        )

    def test_counts_prior_test_versions(self):
        self.assertEqual(
            resolve_version(
                '1.0.0.99-rust',
                ['refs/tags/rust-test-1.0.3.73-test.399-rust'],
                400,
            ),
            '1.0.3.74-test.400-rust',
        )

    def test_counts_legacy_test_records_without_rust_suffix(self):
        self.assertEqual(
            resolve_version(
                '1.0.0.99-rust',
                ['refs/tags/rust-test-1.0.3.73-test.399'],
                400,
            ),
            '1.0.3.74-test.400-rust',
        )

    def test_selects_numeric_maximum_from_unsorted_channels(self):
        self.assertEqual(
            resolve_version(
                '1.0.0.99-rust',
                ['v1.0.9.99-rust', 'v2.0.0.0', 'v1.0.10.9-rust'],
                400,
            ),
            '1.0.10.10-test.400-rust',
        )

    def test_respects_a_newer_requested_line(self):
        self.assertEqual(
            resolve_version('1.1.0.0-rust', ['v1.0.3.73-rust'], 400),
            '1.1.0.0-test.400-rust',
        )

    def test_carries_revision_overflow_into_patch(self):
        self.assertEqual(
            resolve_version('1.0.0.99-rust', ['v1.0.3.99-rust'], 400),
            '1.0.4.0-test.400-rust',
        )

    def test_uses_requested_version_when_no_rust_tags_exist(self):
        self.assertEqual(
            resolve_version('1.2.3.45-rust', ['v1.2.9.99'], 400),
            '1.2.3.45-test.400-rust',
        )

    def test_rejects_unrecognized_version_shapes(self):
        with self.assertRaises(ValueError):
            resolve_version('1.2.3-rust', [], 400)


if __name__ == '__main__':
    unittest.main()
