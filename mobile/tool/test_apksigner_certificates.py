import unittest

from parse_apksigner_certificates import parse_signer_certificates


class ParseSignerCertificatesTests(unittest.TestCase):
    def test_normalizes_hex_case_whitespace_and_colon_separators(self):
        digest = "a1" * 32
        grouped = " : ".join(
            digest[index : index + 2] for index in range(0, 64, 2)
        )
        output = f"V2 Signer: certificate SHA-256 digest : {grouped.upper()}\n"

        self.assertEqual(parse_signer_certificates(output), [digest])

    def test_supports_build_tools_signer_labels_and_deduplicates_schemes(self):
        first = "a1" * 32
        second = "b2" * 32
        output = (
            f"V2 Signer: certificate SHA-256 digest: {first}\n"
            f"V3 Signer: certificate SHA-256 digest: {first}\n"
            f"V2 Signer #2: certificate SHA-256 digest: {second}\n"
        )

        self.assertEqual(
            parse_signer_certificates(output),
            sorted([first, second]),
        )

    def test_returns_all_signers_in_stable_order(self):
        first = "b2" * 32
        second = "a1" * 32
        output = (
            f"Signer #2 certificate SHA-256 digest: {second}\n"
            f"Signer #1 certificate SHA-256 digest: {first}\n"
        )

        self.assertEqual(
            parse_signer_certificates(output),
            sorted([first, second]),
        )

    def test_rejects_missing_digest(self):
        with self.assertRaisesRegex(ValueError, "no signer"):
            parse_signer_certificates(
                "Verified using v2 scheme (APK Signature Scheme v2)"
            )

    def test_rejects_short_or_non_hex_digest(self):
        for digest in ("a1" * 31, ("a1" * 31) + "az"):
            with self.subTest(digest=digest):
                output = f"Signer #1 certificate SHA-256 digest: {digest}"
                with self.assertRaisesRegex(ValueError, "64 hex characters"):
                    parse_signer_certificates(output)

    def test_rejects_malformed_digest_even_when_another_signer_is_valid(self):
        output = (
            f"Signer #1 certificate SHA-256 digest: {'a1' * 32}\n"
            "Signer #2 certificate SHA-256 digest: not-a-digest\n"
        )

        with self.assertRaisesRegex(ValueError, "64 hex characters"):
            parse_signer_certificates(output)


if __name__ == "__main__":
    unittest.main()
