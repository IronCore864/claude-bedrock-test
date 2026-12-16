from inventory import Inventory
from inventory.importer import import_csv


def test_import_csv(tmp_path) -> None:
    p = tmp_path / "items.csv"
    p.write_text("sku,name,price,quantity\nA1,Widget,2.50,4\nB2,Gadget,10.00,1\n")
    inv = Inventory()
    assert import_csv(inv, str(p)) == 2
    assert inv.total_value_cents() == 2000
