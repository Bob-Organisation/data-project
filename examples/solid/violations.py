"""Order processing with deliberate SOLID violations (demo for the solid-check skill)."""
import sqlite3


class OrderManager:
    # S: one class validates, prices, persists, e-mails and formats the receipt.
    # D: it builds its own concrete SQLite connection instead of receiving an abstraction.
    def __init__(self):
        self.db = sqlite3.connect("orders.db")

    def process(self, order: dict) -> str:
        if not order.get("items"):
            raise ValueError("empty order")
        total = self.compute_total(order)
        self.db.execute("INSERT INTO orders (total) VALUES (?)", (total,))
        self.db.commit()
        self.send_email(order["email"], f"Your total is {total}")
        return f"RECEIPT\nTotal: {total:.2f}"

    def compute_total(self, order: dict) -> float:
        # O: every new customer type means editing this if/elif chain.
        total = sum(i["price"] * i["qty"] for i in order["items"])
        kind = order["customer_type"]
        if kind == "regular":
            return total
        elif kind == "vip":
            return total * 0.9
        elif kind == "employee":
            return total * 0.7
        raise ValueError(f"unknown customer type {kind}")

    def send_email(self, to: str, body: str) -> None:
        print(f"mail to {to}: {body}")


class Worker:
    # I: a fat interface; every implementer must support all of it.
    def work(self): ...
    def eat(self): ...
    def sleep(self): ...


class Robot(Worker):
    def work(self):
        print("working")

    # I + L: forced to stub methods that make no sense, and they break the contract.
    def eat(self):
        raise NotImplementedError("robots do not eat")

    def sleep(self):
        raise NotImplementedError("robots do not sleep")


class Bird:
    def fly(self) -> str:
        return "flap"


class Penguin(Bird):
    # L: a Penguin cannot be used wherever a Bird is expected.
    def fly(self) -> str:
        raise RuntimeError("penguins cannot fly")
