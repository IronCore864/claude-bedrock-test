import pytest

from inventory import Inventory, Item


@pytest.fixture
def inv() -> Inventory:
    inv = Inventory()
    inv.add(Item("A1", "Widget", 250, 4))
    inv.add(Item("B2", "Gadget", 1000, 1))
    return inv


def test_total_value(inv: Inventory) -> None:
    assert inv.total_value_cents() == 2000


def test_duplicate_sku_rejected(inv: Inventory) -> None:
    with pytest.raises(ValueError):
        inv.add(Item("A1", "Other", 1))


def test_restock_and_remove(inv: Inventory) -> None:
    inv.restock("A1", 6)
    inv.remove_stock("A1", 3)
    assert inv.get("A1").quantity == 7


def test_remove_too_much(inv: Inventory) -> None:
    with pytest.raises(ValueError):
        inv.remove_stock("B2", 2)


def test_unknown_sku(inv: Inventory) -> None:
    with pytest.raises(ValueError):
        inv.get("nope")
