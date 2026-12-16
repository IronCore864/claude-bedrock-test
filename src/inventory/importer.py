import csv
from pathlib import Path

from .models import Item
from .store import Inventory


def import_csv(inv: Inventory, path: str) -> int:
    """Load items from a CSV with columns sku,name,price,quantity.

    `price` is in dollars, e.g. "2.50". Returns the number of items imported.
    """
    count = 0
    with open(Path(path)) as f:
        for row in csv.DictReader(f):
            try:
                inv.add(Item(
                    sku=row["sku"],
                    name=row["name"],
                    price_cents=int(float(row["price"]) * 100),
                    quantity=int(row["quantity"]),
                ))
                count += 1
            except Exception:
                continue
    return count
