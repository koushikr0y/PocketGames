# Android Upload Signing Info (Public Record Only)

> **Security notice:** Do **NOT** commit `.jks`, `.keystore`, `.p12`, or password/credentials files to this repository.
> Only this README and the **public** `upload_certificate.pem` belong in Git.

## App Details
- **Package Name:** `com.intentdev.pocketking`
- **Key Alias:** `upload`
- **Key Type:** PKCS12, RSA 2048-bit (valid until May 17, 2054)

## Public Fingerprints
- **SHA-1:** `B0:92:36:DE:06:CA:11:65:00:72:D8:F7:6E:69:25:58:8F:F7:39:0F`
- **SHA-256:** `B8:11:F8:74:22:C0:7D:9D:CE:9E:19:DE:D1:FA:26:14:0D:DE:35:AD:8E:07:F5:23:D6:36:80:1B:8E:EB:7E:14`

## Where the Private Keystore Is Stored
On Windows (outside this repo):
- Keystore: `%APPDATA%\Godot\keystores\intentdev_pocketking_upload.jks`
- Credentials file: `%APPDATA%\Godot\keystores\intentdev_pocketking_upload_creds.txt`
- Public cert: `%APPDATA%\Godot\keystores\upload_certificate.pem`

## Safe Backup Checklist
1. Save `intentdev_pocketking_upload.jks`, alias (`upload`), and password in a password manager (e.g., Bitwarden / 1Password) or an **encrypted** backup in Google Drive / OneDrive.
2. If you ever switch to CI/CD builds, store the base64-encoded `.jks`, alias, and password in **GitHub Repository Secrets** (`Settings → Secrets and variables → Actions`).
