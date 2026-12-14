# Sunucu testleri kimliksiz misafir hesabı açabilir (canlıda kapalı; bkz.
# app/api/account.py _guest_bootstrap_allowed).
import os

os.environ.setdefault('OKEYX_GUEST_BOOTSTRAP', '1')
