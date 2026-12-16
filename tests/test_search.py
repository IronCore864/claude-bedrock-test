from inventory import Inventory, Item


def test_search() -> None:
    inv = Inventory()
    inv.add(Item("A1", "Blue Widget", 100, 1))
    inv.add(Item("B2", "Gadget", 100, 1))
    assert [i.sku for i in inv.search("Widget")] == ["A1"]
