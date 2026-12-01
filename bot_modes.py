import re


SAM_ALTMAN_ACTIVATION_TEXT = "GIMME THE RAM"
SAM_ALTMAN_DEACTIVATION_TEXT = "ram altman disabled"
ESHANT_USER_ID = "users/106475513799107614379"
ESHANT_EMAIL = "eshant.sonhar@gmail.com"
ESHANT_REPLY_TEXT = "we dont want all that talk over there"


def is_eshant_reply_user(sender):
    if not sender:
        return False
    name = (sender.get("name") or "").strip().casefold()
    email = (sender.get("email") or "").strip().casefold()
    display_name = (sender.get("displayName") or "").strip().casefold()
    return (
        name == ESHANT_USER_ID.casefold()
        or email == ESHANT_EMAIL.casefold()
        or "eshant" in display_name
    )


def is_sam_altman_mode_command(text):
    return bool(re.search(r"\bsonny\s+ram\b", text or "", re.IGNORECASE))


def is_sam_altman_deactivation_command(text):
    return bool(re.search(r"\bsonny\s+no\s+ram\b", text or "", re.IGNORECASE))


def mentions_ram(text):
    return bool(re.search(r"\bram\b", text or "", re.IGNORECASE))
