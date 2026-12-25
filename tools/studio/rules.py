"""The offer rules in godot/run/build.gd, for simulated picks.

Keep this in step with build.gd. Everything is unlocked here, so it leaves out
the locks a new player starts with.
"""
from random import random

RARITIES = ["Common", "Rare", "Epic", "Legendary"]
FAMILIES = ["Weapon", "Exploit", "Movement", "Stat", "Synergy"]
WEAPONS = ["Carbine", "Shotgun", "Bow", "Blaster"]
CHOICES = 3
OPENING = 4
OFFENSIVE = ["Weapon", "Exploit"]
MAX_SHARED_TAGS = 3


def has_tag(cards, owned, tag):
    return any(tag in cards[key]["tags"] for key in owned)


def eligible(cards, owned, weapon, key):
    """Whether the next level of an upgrade can be offered to this build."""
    card = cards[key]
    if card["weight"] <= 0 or owned.get(key, 0) >= card["levels"]:
        return False
    if card["guns"] and weapon not in card["guns"]:
        return False
    if any(other in owned for other in card["excludes"]):
        return False
    return (key in owned or not card["needs"]
            or any(need in owned or has_tag(cards, owned, need) for need in card["needs"]))


def pull(cards, levels, owned, key):
    card = cards[key]
    shared = sum(has_tag(cards, owned, tag) for tag in card["tags"])
    return (card["weight"] / 100 * (1 + levels["tag_pull"] * min(MAX_SHARED_TAGS, shared))
            * (levels["owned_pull"] if key in owned else 1))


def weighted(roll, weights):
    left = roll() * sum(weights.values())
    chosen = ""
    for chosen, weight in weights.items():
        left -= weight
        if left < 0:
            break
    return chosen


def offer(cards, levels, owned, weapon, favour="", roll=random):
    """Each card rolls its rarity, then its family, then the upgrade."""
    open_ids = [key for key in cards if eligible(cards, owned, weapon, key)]
    picks = []
    while len(picks) < CHOICES and open_ids:
        pool = open_ids
        if favour in RARITIES:
            lowest = RARITIES.index(favour)
            pool = [key for key in open_ids if RARITIES.index(cards[key]["rarity"]) >= lowest] or open_ids
        elif favour in FAMILIES and len(picks) < CHOICES - 1:
            pool = [key for key in open_ids if cards[key]["family"] == favour] or open_ids
        if not picks and not favour and sum(owned.values()) < OPENING:
            pool = [key for key in open_ids if cards[key]["family"] in OFFENSIVE] or open_ids
        for field in ("rarity", "family"):
            kinds = {cards[key][field]: levels[field][cards[key][field]] for key in pool}
            kind = weighted(roll, kinds)
            pool = [key for key in pool if cards[key][field] == kind]
        chosen = weighted(roll, {key: pull(cards, levels, owned, key) for key in pool})
        picks.append(chosen)
        open_ids.remove(chosen)
    return picks
