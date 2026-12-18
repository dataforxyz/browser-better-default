#!/usr/bin/env python3
"""Read the extension ID and version from a CRX3 package.

Prints "<id> <version>". The ID comes from the signed header, the same place
Chrome takes it from, and must match the hash of one of the package's RSA keys.
"""

import hashlib
import io
import json
import struct
import sys
import zipfile

MAGIC = b"Cr24"


def _varint(buf, i):
    value = shift = 0
    while True:
        if i >= len(buf):
            raise ValueError("truncated CRX header")
        byte = buf[i]
        i += 1
        value |= (byte & 0x7F) << shift
        if byte < 0x80:
            return value, i
        shift += 7


def _fields(buf):
    """Yield (field number, value) for the varint and length-delimited fields."""
    i = 0
    while i < len(buf):
        key, i = _varint(buf, i)
        field, wire = key >> 3, key & 7
        if wire == 0:
            value, i = _varint(buf, i)
        elif wire == 2:
            size, i = _varint(buf, i)
            if i + size > len(buf):
                raise ValueError("truncated CRX header")
            value, i = buf[i:i + size], i + size
        else:
            raise ValueError(f"unexpected protobuf wire type {wire} in CRX header")
        yield field, value


def extension_id(digest):
    return "".join(chr(ord("a") + int(c, 16)) for c in digest[:16].hex())


def read_crx(path):
    """Return (extension id, version, zipfile.ZipFile) for a CRX3 file."""
    with open(path, "rb") as f:
        data = f.read()
    if len(data) < 12 or data[:4] != MAGIC:
        raise ValueError(f"{path} is not a CRX package")
    version, header_size = struct.unpack_from("<II", data, 4)
    if version != 3:
        raise ValueError(f"{path} is CRX{version}; expected CRX3")
    header = data[12:12 + header_size]
    if len(header) != header_size:
        raise ValueError("truncated CRX header")

    rsa_keys, signed = [], None
    for field, value in _fields(header):
        if field == 2:  # sha256_with_rsa: AsymmetricKeyProof
            rsa_keys += [v for f, v in _fields(value) if f == 1]
        elif field == 10000:  # signed_header_data: SignedData
            signed = value
    crx_id = next((v for f, v in _fields(signed or b"") if f == 1), None)
    if not crx_id or len(crx_id) != 16:
        raise ValueError("CRX header has no extension ID")
    if not any(hashlib.sha256(key).digest()[:16] == crx_id for key in rsa_keys):
        raise ValueError("CRX extension ID does not match its signing key")

    archive = zipfile.ZipFile(io.BytesIO(data[12 + header_size:]))
    manifest = json.loads(archive.read("manifest.json"))
    return extension_id(crx_id), manifest["version"], archive


def main(argv):
    if len(argv) != 2:
        print("usage: crx_info.py <file.crx>", file=sys.stderr)
        return 2
    ext_id, version, _ = read_crx(argv[1])
    print(ext_id, version)
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv))
