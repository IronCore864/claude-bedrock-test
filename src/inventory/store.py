from .models import Item


class Inventory:
    def __init__(self) -> None:
        self._items: dict[str, Item] = {}

    def add(self, item: Item) -> None:
        if item.sku in self._items:
            raise ValueError(f"duplicate sku: {item.sku}")
        self._items[item.sku] = item

    def get(self, sku: str) -> Item:
        try:
            return self._items[sku]
        except KeyError:
            raise ValueError(f"unknown sku: {sku}") from None

    def restock(self, sku: str, amount: int) -> None:
        if amount <= 0:
            raise ValueError("amount must be > 0")
        self.get(sku).quantity += amount

    def remove_stock(self, sku: str, amount: int) -> None:
        if amount <= 0:
            raise ValueError("amount must be > 0")
        item = self.get(sku)
        if amount > item.quantity:
            raise ValueError(f"insufficient stock for {sku}")
        item.quantity -= amount

    def total_value_cents(self) -> int:
        return sum(i.total_value_cents for i in self._items.values())

    def __len__(self) -> int:
        return len(self._items)

    def search(self, query: str) -> list[Item]:
        """Return items whose name contains `query`, ignoring case."""
        return [i for i in self._items.values() if query in i.name]
