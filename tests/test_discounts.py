from inventory import Inventory, Item


def test_apply_discount() -> None:
    inv = Inventory()
    inv.add(Item("A1", "Widget", 1000, 1))
    inv.apply_discount("A1", 10)
    assert inv.get("A1").price_cents == 900


def test_low_stock() -> None:
    inv = Inventory()
    inv.add(Item("A1", "Widget", 100, 2))
    inv.add(Item("B2", "Gadget", 100, 50))
    assert inv.low_stock() == ["A1"]


def test_discontinue() -> None:
    inv = Inventory()
    inv.add(Item("A1", "Widget", 100, 2))
    inv.discontinue("A1")
    assert len(inv) == 0
