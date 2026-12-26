"""Inert source-only reference for a typed schema-v1 draft.

The caller provides synthetic reviewed data/validation in tests. This module
does not authenticate a user, verify a live snapshot, save, dispatch or apply.
"""
from __future__ import annotations

import copy
import hashlib
import json
import math
import re


class DraftRefusal(ValueError):
    """Stable bounded reason, not backend exception text."""


def refuse(reason):
    raise DraftRefusal(reason)


def strict_json(text):
    """Review transport syntax: reject duplicates/non-finite and bound input."""
    if type(text) is not str:
        refuse("invalid-json")
    try:
        if len(text.encode("utf-8")) > 4 * 1024 * 1024:
            refuse("invalid-json")
    except UnicodeError:
        refuse("invalid-json")

    def pairs(items):
        obj = {}
        for key, value in items:
            if key in obj:
                refuse("duplicate-field")
            obj[key] = value
        return obj

    def safe_integer(value):
        if len(value.lstrip("-")) > 16:
            refuse("invalid-json")
        number = int(value)
        if abs(number) > (1 << 53) - 1:
            refuse("invalid-json")
        return number

    def finite_float(value):
        number = float(value)
        if not math.isfinite(number):
            refuse("invalid-json")
        return number

    def valid_unicode(value, depth=0):
        if depth > 64:
            refuse("invalid-json")
        if isinstance(value, str):
            value.encode("utf-8")
        elif isinstance(value, dict):
            for key, item in value.items():
                key.encode("utf-8")
                valid_unicode(item, depth + 1)
        elif isinstance(value, list):
            for item in value:
                valid_unicode(item, depth + 1)

    try:
        result = json.loads(
            text, object_pairs_hook=pairs, parse_float=finite_float, parse_int=safe_integer,
            parse_constant=lambda _: refuse("invalid-json")
        )
        valid_unicode(result)
        return result
    except DraftRefusal:
        raise
    except (ValueError, UnicodeError, RecursionError, OverflowError):
        refuse("invalid-json")


def canonical_bytes(value):
    # Matches existing backend _json_bytes; this is an equality witness only.
    try:
        return json.dumps(
            value, ensure_ascii=False, separators=(",", ":"), sort_keys=True,
            allow_nan=False,
        ).encode("utf-8")
    except (TypeError, ValueError, UnicodeError, RecursionError):
        refuse("invalid-snapshot")


def bundle_hashes(bundle):
    return {
        "profile": hashlib.sha256(canonical_bytes(bundle["profile"])).hexdigest(),
        "graphics": hashlib.sha256(canonical_bytes(bundle["graphics"])).hexdigest(),
        "cfg": hashlib.sha256(bundle["cfg"].encode("utf-8")).hexdigest(),
    }


def unchanged(a, b):
    return canonical_bytes(a) == canonical_bytes(b)


def closed(value, fields, reason):
    if type(value) is not dict or set(value) != fields:
        refuse(reason)


def patch_object(value, permitted):
    if type(value) is not dict or set(value) - permitted:
        refuse("unsupported-patch")
    return value


def normalize_bundle(validation, name, bundle):
    try:
        profile = validation.normalize_profile(name, bundle["profile"])
        graphics = validation.normalize_graphics(name, bundle["graphics"], profile)
        cfg = validation.validate_cfg(bundle["cfg"])
    except ValueError:
        refuse("invalid-draft")
    return {"profile": profile, "graphics": graphics, "cfg": cfg}


# Match only the actual verified existing sensitivity command. Preserve the
# bytes outside its value token, including CRLF, indentation, comments and
# other (opaque) existing commands. Do not accept arbitrary CFG text from patch.
SENSITIVITY_TOKEN = re.compile(
    r'(?im)^[ \t]*sensitivity[ \t]+(?P<value>"[^"\r\n]*"|[0-9]+(?:\.[0-9]+)?)'
    r'[ \t]*(?://[^\r\n]*)?(?=\r?$)'
)


def stage_sensitivity(validation, cfg, value):
    if type(value) is not str:
        refuse("invalid-draft")
    try:
        validation.validate_cfg('sensitivity "' + value + '"')
    except ValueError:
        refuse("invalid-draft")
    # Guard even when backend parser changes: no arbitrary command/line input.
    if not re.fullmatch(r"[0-9]+(?:\.[0-9]+)?", value):
        refuse("invalid-draft")
    matches = list(SENSITIVITY_TOKEN.finditer(cfg))
    if len(matches) != 1:
        refuse("invalid-snapshot")
    start, end = matches[0].span("value")
    old = cfg[start:end]
    replacement = '"' + value + '"' if old.startswith('"') else value
    draft = cfg[:start] + replacement + cfg[end:]
    try:
        validation.validate_cfg(draft)
    except ValueError:
        refuse("invalid-draft")
    return draft


def stage_draft(validation, snapshot, request):
    """Return a strict in-memory draft only. No authority or side effects."""
    closed(snapshot, {"revision", "profile", "graphics", "cfg"}, "invalid-snapshot")
    closed(request, {"contractVersion", "profileId", "baseRevision", "baseHashes", "patch"}, "invalid-request")
    if type(request["contractVersion"]) is not int or request["contractVersion"] != 1:
        refuse("unsupported-contract")
    name = request["profileId"]
    if type(name) is not str or name not in validation.PROFILE_CFG_FILES:
        refuse("invalid-profile")
    if type(snapshot["revision"]) is not int or not 1 <= snapshot["revision"] <= (1 << 53) - 1:
        refuse("invalid-snapshot")
    if type(request["baseRevision"]) is not int or request["baseRevision"] != snapshot["revision"]:
        refuse("stale-base")
    # Only a canonical existing base is eligible. Tolerant historic/local
    # imports must be resolved elsewhere, not silently remapped into a draft.
    base = {key: snapshot[key] for key in ("profile", "graphics", "cfg")}
    normalized_base = normalize_bundle(validation, name, base)
    if not unchanged(normalized_base, base):
        refuse("invalid-snapshot")
    closed(request["baseHashes"], {"profile", "graphics", "cfg"}, "invalid-request")
    if any(type(h) is not str or not re.fullmatch("[0-9a-f]{64}", h) for h in request["baseHashes"].values()):
        refuse("invalid-request")
    if request["baseHashes"] != bundle_hashes(base):
        refuse("stale-base")
    patch = patch_object(request["patch"], {"profile", "graphics", "cfg"})
    candidate = copy.deepcopy(base)
    # Identity, CFG mapping, website URL and voice-binds are not editable in this initial
    # prototype. URL changes need separately scoped editor authorization and voice needs typed bind semantics.
    profile_fields = set(validation.PROFILE_FIELDS) - {
        "SchemaVersion", "ProfileName", "CfgDownloadUrl", "VoicePushToTalkKey", "LaunchWebsiteUrl"
    }
    if "profile" in patch:
        candidate["profile"].update(patch_object(patch["profile"], profile_fields))
    if "graphics" in patch:
        graphics = patch_object(patch["graphics"], {"RefreshPolicy", "ScalingMode", "Settings"})
        for key in ("RefreshPolicy", "ScalingMode"):
            if key in graphics:
                candidate["graphics"][key] = graphics[key]
        if "Settings" in graphics:
            settings = patch_object(graphics["Settings"], set(validation.GRAPHICS_RULES))
            if ("Width" in settings) != ("Height" in settings):
                refuse("invalid-draft")
            candidate["graphics"]["Settings"].update(settings)
    if "cfg" in patch:
        cfg_patch = patch_object(patch["cfg"], {"Sensitivity"})
        if "Sensitivity" in cfg_patch:
            candidate["cfg"] = stage_sensitivity(validation, candidate["cfg"], cfg_patch["Sensitivity"])
    result = normalize_bundle(validation, name, candidate)
    return {
        "reviewOnly": True,
        "status": "DraftStaged",
        "baseRevision": snapshot["revision"],
        "changed": not unchanged(result, base),
        "draft": result,
    }
