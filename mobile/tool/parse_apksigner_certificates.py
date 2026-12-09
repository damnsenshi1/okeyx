import re
import sys


_SIGNER_DIGEST = re.compile(
    r"^\s*Signer\s+#\s*(\d+)\s+certificate\s+SHA-256\s+digest\s*:\s*(.*?)\s*$",
    re.IGNORECASE,
)


def parse_signer_certificates(output: str) -> list[str]:
    certificates = []
    for line in output.splitlines():
        match = _SIGNER_DIGEST.match(line)
        if match is None:
            continue

        digest = re.sub(r"[\s:]", "", match.group(2)).lower()
        if not re.fullmatch(r"[0-9a-f]{64}", digest):
            raise ValueError(
                f"signer #{match.group(1)} SHA-256 digest must contain exactly 64 hex characters"
            )
        certificates.append(digest)

    if not certificates:
        raise ValueError("no signer SHA-256 digests found")
    return sorted(certificates)


def main() -> int:
    try:
        certificates = parse_signer_certificates(sys.stdin.read())
    except ValueError as error:
        print(error, file=sys.stderr)
        return 1
    print("\n".join(certificates))
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
