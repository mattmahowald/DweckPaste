# Who signs DweckPaste. Read by build.sh and make-installer.sh.
# The team is fixed so that a certificate from another team on the same Mac is never used by mistake.
team=5B9BN45Z4V
notary_profile=DweckPaste
# GitHub's machines keep the login in a keychain of their own.
notary_login=(--keychain-profile $notary_profile)
if [[ -n $NOTARY_KEYCHAIN ]]; then notary_login+=(--keychain "$NOTARY_KEYCHAIN"); fi

# Prints the fingerprint of this team's Developer ID certificate, or nothing if the keychain has none.
developer_id() {
  security find-identity -v -p codesigning | awk -v team="($team)" '/"Developer ID Application:/ && index($0, team) && !found { print $2; found = 1 }'
}
