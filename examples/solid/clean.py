"""The same domain as violations.py, refactored to respect SOLID."""
from abc import ABC, abstractmethod
from dataclasses import dataclass


# ---- O: new customer types are new classes, not new branches ---------------------------
class PricingPolicy(ABC):
    @abstractmethod
    def apply(self, subtotal: float) -> float: ...


class RegularPricing(PricingPolicy):
    def apply(self, subtotal: float) -> float:
        return subtotal


class VipPricing(PricingPolicy):
    def apply(self, subtotal: float) -> float:
        return subtotal * 0.9


class EmployeePricing(PricingPolicy):
    def apply(self, subtotal: float) -> float:
        return subtotal * 0.7


PRICING: dict[str, PricingPolicy] = {
    "regular": RegularPricing(),
    "vip": VipPricing(),
    "employee": EmployeePricing(),
}


# ---- D: abstractions for infrastructure, injected into the high-level code -------------
class OrderRepository(ABC):
    @abstractmethod
    def save(self, total: float) -> None: ...


class Notifier(ABC):
    @abstractmethod
    def notify(self, to: str, body: str) -> None: ...


class ConsoleNotifier(Notifier):
    def notify(self, to: str, body: str) -> None:
        print(f"mail to {to}: {body}")


# ---- S: each class has one job ---------------------------------------------------------
@dataclass
class Order:
    items: list[dict]
    email: str
    customer_type: str


class OrderPricer:
    def total(self, order: Order) -> float:
        subtotal = sum(i["price"] * i["qty"] for i in order.items)
        return PRICING[order.customer_type].apply(subtotal)


class ReceiptFormatter:
    def format(self, total: float) -> str:
        return f"RECEIPT\nTotal: {total:.2f}"


class OrderService:
    def __init__(self, pricer: OrderPricer, repo: OrderRepository, notifier: Notifier,
                 formatter: ReceiptFormatter):
        self._pricer, self._repo, self._notifier, self._formatter = pricer, repo, notifier, formatter

    def process(self, order: Order) -> str:
        if not order.items:
            raise ValueError("empty order")
        total = self._pricer.total(order)
        self._repo.save(total)
        self._notifier.notify(order.email, f"Your total is {total}")
        return self._formatter.format(total)


# ---- I + L: small interfaces; every implementer honors its contract --------------------
class Workable(ABC):
    @abstractmethod
    def work(self) -> None: ...


class Feedable(ABC):
    @abstractmethod
    def eat(self) -> None: ...


class Human(Workable, Feedable):
    def work(self) -> None:
        print("working")

    def eat(self) -> None:
        print("eating")


class Robot(Workable):  # only what a robot really does
    def work(self) -> None:
        print("working")


class Bird(ABC):
    @abstractmethod
    def move(self) -> str: ...


class Sparrow(Bird):
    def move(self) -> str:
        return "flies"


class Penguin(Bird):  # substitutable: move() works for every Bird
    def move(self) -> str:
        return "swims"
