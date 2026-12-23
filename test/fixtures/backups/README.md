# Frozen backup fixtures

`walletmelt_v1.12.0_encrypted.bin` was written by the v1.12.0 code (commit
`ae95e0f`) through `WalletMeltJsonBackupService.createBackup`, with test data
only. The receipt row uses the
app's `legacy_receipt_<expenseId>` id, the only id the app writes. Passphrase: `fixture-passphrase`.

Never regenerate or edit it. If a test on it fails, the code broke old
backups. Add a new file for a newer release instead.
