#!/usr/bin/env python3
"""Sets up the parts of App Store Connect that fastlane deliver does not: the
in-app purchases, the subscriptions, and the app's price and availability.

Run by the "Store setup" workflow. Reads AppStore/store.json; needs
ASC_KEY_ID, ASC_ISSUER_ID and ASC_KEY_PATH (see Scripts/asc.py).

Safe to run again: whatever exists is updated or left alone.

- In-app purchases: names, descriptions, review note, Family Sharing, price
  and availability. store.json is the source of truth for the price: when the
  base territory's price differs, a new price schedule replaces it (people who
  already bought are not affected). Availability is only set where none exists.
- Subscriptions: the group and its display names, then each subscription with
  its names, review note, Family Sharing, period, price in every territory
  (Apple's equalized price for the base territory's price), availability, a
  free introductory offer in every territory, and the review screenshot. A
  subscription's price is only set where a territory has none, because
  changing a live subscription price is a decision about existing subscribers.
- The billing grace period for the app's subscriptions.
- Products listed under "removed_from_sale" are taken off sale in every
  territory, but not deleted, so earlier purchases stay valid.

Each product's review screenshot is uploaded from AppStore/purchase-review.png
once that exists, and replaced when the one in App Store Connect is a different
picture (its checksum differs), so a new purchase screen reaches review.
"""
import datetime
import hashlib
import json
import sys
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
from asc import NotFound, SyncError, client_from_environment  # noqa: E402

ROOT = Path(__file__).resolve().parent.parent
CONFIG = json.loads((ROOT / "AppStore" / "store.json").read_text(encoding="utf-8"))
REVIEW_SCREENSHOT = ROOT / "AppStore" / "purchase-review.png"


class Store:
    def __init__(self, api):
        self.api = api
        self._territories = None

    def get(self, path, params=None):
        return self.api.request("GET", path, params)

    def post(self, path, body):
        return self.api.request("POST", path, body=body)

    def patch(self, path, body):
        return self.api.request("PATCH", path, body=body)

    def delete(self, path):
        return self.api.request("DELETE", path)

    def territories(self):
        if self._territories is None:
            self._territories = [t["id"] for t in self.get("/v1/territories", {"limit": "200"})["data"]]
        return self._territories

    def run(self):
        apps = self.get("/v1/apps", {"filter[bundleId]": CONFIG["bundle_id"]})["data"]
        if not apps:
            raise SyncError(f"No app with bundle ID {CONFIG['bundle_id']} in App Store Connect.")
        app = apps[0]["id"]
        print(f"App {CONFIG['bundle_id']}: {app}")
        self.app_price(app)
        self.app_availability(app)
        for product in CONFIG["in_app_purchases"]:
            self.in_app_purchase(app, product)
        for pid in CONFIG.get("removed_from_sale", []):
            self.remove_from_sale(app, pid)
        for group in CONFIG.get("subscription_groups", []):
            self.subscription_group(app, group)
        if "billing_grace_period" in CONFIG:
            self.billing_grace_period(app, CONFIG["billing_grace_period"])

    def all_pages(self, path, params=None):
        """Every item of a paged list, and everything it included."""
        data, included = [], []
        params = dict(params or {}, limit=(params or {}).get("limit", "200"))
        while path:
            page = self.get(path, params)
            data += page["data"]
            included += page.get("included", [])
            following = page.get("links", {}).get("next")
            path = following.replace("https://api.appstoreconnect.apple.com", "") if following else None
            params = None
        return data, included

    def price_point(self, path, territory, price):
        """The price point in `territory` whose customer price is `price`."""
        points, _ = self.all_pages(path, {"filter[territory]": territory})
        for point in points:
            if abs(float(point["attributes"]["customerPrice"]) - price) < 0.001:
                return point
        raise SyncError(f"No price point of {price} in {territory} under {path}.")

    # The app: free, everywhere -------------------------------------------------

    def app_price(self, app):
        try:
            schedule = self.get(f"/v1/apps/{app}/appPriceSchedule", {"include": "manualPrices"})
            if schedule.get("included"):
                print("App price: already set, left alone.")
                return
        except NotFound:
            pass
        territory = CONFIG["price_territory"]
        points = self.get(f"/v1/apps/{app}/appPricePoints",
                          {"filter[territory]": territory, "limit": "200"})["data"]
        point = next(p for p in points if float(p["attributes"]["customerPrice"]) == CONFIG["app_price"])
        self.post("/v1/appPriceSchedules", {
            "data": {
                "type": "appPriceSchedules",
                "relationships": {
                    "app": {"data": {"type": "apps", "id": app}},
                    "baseTerritory": {"data": {"type": "territories", "id": territory}},
                    "manualPrices": {"data": [{"type": "appPrices", "id": "${price}"}]},
                },
            },
            "included": [{
                "type": "appPrices", "id": "${price}",
                "attributes": {"startDate": None},
                "relationships": {"appPricePoint": {"data": {"type": "appPricePoints", "id": point["id"]}}},
            }],
        })
        print(f"App price: set to {CONFIG['app_price']} ({territory}), every territory follows.")

    def app_availability(self, app):
        try:
            self.get(f"/v1/apps/{app}/appAvailabilityV2")
            print("App availability: already set, left alone.")
            return
        except NotFound:
            pass
        territories = self.territories()
        self.post("/v2/appAvailabilities", {
            "data": {
                "type": "appAvailabilities",
                "attributes": {"availableInNewTerritories": True},
                "relationships": {
                    "app": {"data": {"type": "apps", "id": app}},
                    "territoryAvailabilities": {"data": [
                        {"type": "territoryAvailabilities", "id": f"${{{t}}}"} for t in territories]},
                },
            },
            "included": [{
                "type": "territoryAvailabilities", "id": f"${{{t}}}",
                "attributes": {"available": True},
                "relationships": {"territory": {"data": {"type": "territories", "id": t}}},
            } for t in territories],
        })
        print(f"App availability: all {len(territories)} territories, and new ones as they come.")

    # In-app purchases ---------------------------------------------------------

    def in_app_purchase(self, app, product):
        pid = product["product_id"]
        attributes = {
            "name": product["reference_name"],
            "reviewNote": product["review_note"],
            "familySharable": product["family_sharable"],
        }
        found = self.get(f"/v1/apps/{app}/inAppPurchasesV2",
                         {"filter[productId]": pid, "limit": "200"})["data"]
        if found:
            iap = found[0]["id"]
            # Family Sharing cannot be turned off again once on; never send it twice.
            if found[0]["attributes"].get("familySharable"):
                attributes.pop("familySharable")
            self.patch(f"/v2/inAppPurchases/{iap}", {"data": {
                "type": "inAppPurchases", "id": iap, "attributes": attributes}})
            print(f"{pid}: updated")
        else:
            iap = self.post("/v2/inAppPurchases", {"data": {
                "type": "inAppPurchases",
                "attributes": {**attributes, "productId": pid, "inAppPurchaseType": "NON_CONSUMABLE"},
                "relationships": {"app": {"data": {"type": "apps", "id": app}}},
            }})["data"]["id"]
            print(f"{pid}: created")
        self.localizations(iap, product)
        self.iap_price(iap, product)
        self.iap_availability(iap, pid)
        self.review_screenshot(iap, pid)

    def localizations(self, iap, product):
        existing = {item["attributes"]["locale"]: item for item in self.get(
            f"/v2/inAppPurchases/{iap}/inAppPurchaseLocalizations", {"limit": "50"})["data"]}
        locked = []
        for locale, (name, description) in product["localizations"].items():
            attributes = {"name": name, "description": description}
            if locale in existing:
                current = existing[locale]["attributes"]
                if current.get("name") == name and current.get("description") == description:
                    continue
                try:
                    self.patch(f"/v1/inAppPurchaseLocalizations/{existing[locale]['id']}", {"data": {
                        "type": "inAppPurchaseLocalizations", "id": existing[locale]["id"],
                        "attributes": attributes}})
                except SyncError as error:
                    # Apple does not let the API edit text that is approved
                    # and live (state ACTIVE); that is changed by hand.
                    if "UNMODIFIABLE" not in str(error):
                        raise
                    locked.append(locale)
            else:
                self.post("/v1/inAppPurchaseLocalizations", {"data": {
                    "type": "inAppPurchaseLocalizations",
                    "attributes": {**attributes, "locale": locale},
                    "relationships": {"inAppPurchaseV2": {"data": {"type": "inAppPurchases", "id": iap}}},
                }})
        print(f"  names and descriptions: {', '.join(product['localizations'])}")
        if locked:
            print(f"::warning::{product['product_id']}: the approved name and description in "
                  f"{', '.join(locked)} cannot be changed through the API and were left as they are. "
                  "Change them by hand in App Store Connect if wanted; that goes to review.")

    def iap_price(self, iap, product):
        territory = CONFIG["price_territory"]
        current = self.current_iap_price(iap, territory)
        if current is not None and abs(current - product["price"]) < 0.001:
            print(f"  price: {current} in {territory}, as in store.json")
            return
        point = self.price_point(f"/v2/inAppPurchases/{iap}/pricePoints", territory, product["price"])
        self.post("/v1/inAppPurchasePriceSchedules", {
            "data": {
                "type": "inAppPurchasePriceSchedules",
                "relationships": {
                    "inAppPurchase": {"data": {"type": "inAppPurchases", "id": iap}},
                    "baseTerritory": {"data": {"type": "territories", "id": territory}},
                    "manualPrices": {"data": [{"type": "inAppPurchasePrices", "id": "${price}"}]},
                },
            },
            "included": [{
                "type": "inAppPurchasePrices", "id": "${price}",
                "attributes": {"startDate": None},
                "relationships": {
                    "inAppPurchaseV2": {"data": {"type": "inAppPurchases", "id": iap}},
                    "inAppPurchasePricePoint": {"data": {"type": "inAppPurchasePricePoints", "id": point["id"]}},
                },
            }],
        })
        was = f" (was {current})" if current is not None else ""
        print(f"  price: {point['attributes']['customerPrice']} in {territory}{was}, equalized elsewhere")

    def current_iap_price(self, iap, territory):
        """The base territory's price in effect today, or None when there is none."""
        try:
            prices, included = self.all_pages(
                f"/v1/inAppPurchasePriceSchedules/{iap}/manualPrices",
                {"filter[territory]": territory, "include": "inAppPurchasePricePoint"})
        except NotFound:
            return None
        points = {item["id"]: item for item in included if item["type"] == "inAppPurchasePricePoints"}
        today = datetime.date.today().isoformat()
        current = None
        for price in prices:
            start = price["attributes"].get("startDate")
            end = price["attributes"].get("endDate")
            if (start and start > today) or (end and end <= today):
                continue
            point = points.get(price["relationships"]["inAppPurchasePricePoint"]["data"]["id"])
            if point:
                current = float(point["attributes"]["customerPrice"])
        return current

    def iap_availability(self, iap, pid):
        try:
            self.get(f"/v2/inAppPurchases/{iap}/inAppPurchaseAvailability")
            print("  availability: already set, left alone")
            return
        except NotFound:
            pass
        territories = self.territories()
        self.post("/v1/inAppPurchaseAvailabilities", {"data": {
            "type": "inAppPurchaseAvailabilities",
            "attributes": {"availableInNewTerritories": True},
            "relationships": {
                "inAppPurchase": {"data": {"type": "inAppPurchases", "id": iap}},
                "availableTerritories": {"data": [{"type": "territories", "id": t} for t in territories]},
            },
        }})
        print(f"  availability: all {len(territories)} territories")

    def review_screenshot(self, iap, pid):
        self.upload_review_screenshot(
            current=f"/v2/inAppPurchases/{iap}/appStoreReviewScreenshot",
            kind="inAppPurchaseAppStoreReviewScreenshots",
            owner={"inAppPurchaseV2": {"data": {"type": "inAppPurchases", "id": iap}}},
        )

    def upload_review_screenshot(self, current, kind, owner):
        if not REVIEW_SCREENSHOT.exists():
            print(f"  review screenshot: none yet ({REVIEW_SCREENSHOT.relative_to(ROOT)} is missing)")
            return
        data = REVIEW_SCREENSHOT.read_bytes()
        checksum = hashlib.md5(data).hexdigest()
        try:
            existing = self.get(current)["data"]
        except NotFound:
            existing = None
        if existing:
            if existing["attributes"].get("sourceFileChecksum") == checksum:
                print("  review screenshot: already there")
                return
            # A different picture, such as the purchase screen of an earlier
            # version: replace it. A product can hold only one, so the old one
            # goes first.
            try:
                self.delete(f"/v1/{kind}/{existing['id']}")
            except SyncError as error:
                print(f"::warning::review screenshot differs from {REVIEW_SCREENSHOT.relative_to(ROOT)} "
                      f"but could not be removed, so it was left as it is. Replace it by hand in "
                      f"App Store Connect. ({error})")
                return
            print("  review screenshot: removed the old one")
        reserved = self.post(f"/v1/{kind}", {"data": {
            "type": kind,
            "attributes": {"fileName": REVIEW_SCREENSHOT.name, "fileSize": len(data)},
            "relationships": owner,
        }})["data"]
        for operation in reserved["attributes"]["uploadOperations"]:
            self.api.upload(operation, data[operation["offset"]:operation["offset"] + operation["length"]])
        self.patch(f"/v1/{kind}/{reserved['id']}", {"data": {
            "type": kind, "id": reserved["id"],
            "attributes": {"uploaded": True, "sourceFileChecksum": checksum}}})
        print("  review screenshot: uploaded")

    # Taking a product off sale -------------------------------------------------

    def remove_from_sale(self, app, pid):
        found = self.get(f"/v1/apps/{app}/inAppPurchasesV2",
                         {"filter[productId]": pid, "limit": "200"})["data"]
        if not found:
            print(f"{pid}: not in App Store Connect, nothing to take off sale")
            return
        iap = found[0]["id"]
        try:
            availability = self.get(f"/v2/inAppPurchases/{iap}/inAppPurchaseAvailability")["data"]
            territories, _ = self.all_pages(
                f"/v1/inAppPurchaseAvailabilities/{availability['id']}/availableTerritories")
            if not territories and not availability["attributes"].get("availableInNewTerritories"):
                print(f"{pid}: already off sale")
                return
        except NotFound:
            pass
        self.post("/v1/inAppPurchaseAvailabilities", {"data": {
            "type": "inAppPurchaseAvailabilities",
            "attributes": {"availableInNewTerritories": False},
            "relationships": {
                "inAppPurchase": {"data": {"type": "inAppPurchases", "id": iap}},
                "availableTerritories": {"data": []},
            },
        }})
        print(f"{pid}: taken off sale in every territory (not deleted; earlier purchases stay valid)")

    # Subscriptions ------------------------------------------------------------

    def subscription_group(self, app, group):
        name = group["reference_name"]
        found = self.get(f"/v1/apps/{app}/subscriptionGroups",
                         {"filter[referenceName]": name, "limit": "200"})["data"]
        if found:
            group_id = found[0]["id"]
            print(f"Subscription group {name}: exists")
        else:
            group_id = self.post("/v1/subscriptionGroups", {"data": {
                "type": "subscriptionGroups",
                "attributes": {"referenceName": name},
                "relationships": {"app": {"data": {"type": "apps", "id": app}}},
            }})["data"]["id"]
            print(f"Subscription group {name}: created")

        existing = {item["attributes"]["locale"]: item for item in self.all_pages(
            f"/v1/subscriptionGroups/{group_id}/subscriptionGroupLocalizations")[0]}
        for locale, display_name in group["localizations"].items():
            if locale in existing:
                self.patch(f"/v1/subscriptionGroupLocalizations/{existing[locale]['id']}", {"data": {
                    "type": "subscriptionGroupLocalizations", "id": existing[locale]["id"],
                    "attributes": {"name": display_name}}})
            else:
                self.post("/v1/subscriptionGroupLocalizations", {"data": {
                    "type": "subscriptionGroupLocalizations",
                    "attributes": {"name": display_name, "locale": locale},
                    "relationships": {"subscriptionGroup": {
                        "data": {"type": "subscriptionGroups", "id": group_id}}},
                }})
        print(f"  group names: {', '.join(group['localizations'])}")

        for product in group["subscriptions"]:
            self.subscription(group_id, product)

    def subscription(self, group_id, product):
        pid = product["product_id"]
        attributes = {
            "name": product["reference_name"],
            "reviewNote": product["review_note"],
            "familySharable": product["family_sharable"],
            "subscriptionPeriod": product["period"],
            "groupLevel": product["group_level"],
        }
        found = self.get(f"/v1/subscriptionGroups/{group_id}/subscriptions",
                         {"filter[productId]": pid, "limit": "200"})["data"]
        if found:
            subscription = found[0]["id"]
            current = found[0]["attributes"]
            # As with in-app purchases, Family Sharing stays on once turned on.
            if current.get("familySharable"):
                attributes.pop("familySharable")
            # Send only what differs: Apple refuses even an unchanged
            # subscriptionPeriod once the subscription has an offer, such as
            # the free trial (409 SUBSCRIPTION_HAS_EXISTING_OFFERS).
            changed = {key: value for key, value in attributes.items() if current.get(key) != value}
            if changed:
                self.patch(f"/v1/subscriptions/{subscription}", {"data": {
                    "type": "subscriptions", "id": subscription, "attributes": changed}})
                print(f"{pid}: updated {', '.join(changed)}")
            else:
                print(f"{pid}: already up to date")
        else:
            subscription = self.post("/v1/subscriptions", {"data": {
                "type": "subscriptions",
                "attributes": {**attributes, "productId": pid},
                "relationships": {"group": {"data": {"type": "subscriptionGroups", "id": group_id}}},
            }})["data"]["id"]
            print(f"{pid}: created")

        self.subscription_localizations(subscription, product)
        self.subscription_availability(subscription)
        self.subscription_prices(subscription, product)
        if product.get("free_trial"):
            self.free_trial(subscription, product["free_trial"])
        self.upload_review_screenshot(
            current=f"/v1/subscriptions/{subscription}/appStoreReviewScreenshot",
            kind="subscriptionAppStoreReviewScreenshots",
            owner={"subscription": {"data": {"type": "subscriptions", "id": subscription}}},
        )

    def subscription_localizations(self, subscription, product):
        existing = {item["attributes"]["locale"]: item for item in self.all_pages(
            f"/v1/subscriptions/{subscription}/subscriptionLocalizations")[0]}
        for locale, (name, description) in product["localizations"].items():
            attributes = {"name": name, "description": description}
            if locale in existing:
                self.patch(f"/v1/subscriptionLocalizations/{existing[locale]['id']}", {"data": {
                    "type": "subscriptionLocalizations", "id": existing[locale]["id"],
                    "attributes": attributes}})
            else:
                self.post("/v1/subscriptionLocalizations", {"data": {
                    "type": "subscriptionLocalizations",
                    "attributes": {**attributes, "locale": locale},
                    "relationships": {"subscription": {"data": {"type": "subscriptions", "id": subscription}}},
                }})
        print(f"  names and descriptions: {', '.join(product['localizations'])}")

    def subscription_availability(self, subscription):
        try:
            self.get(f"/v1/subscriptions/{subscription}/subscriptionAvailability")
            print("  availability: already set, left alone")
            return
        except NotFound:
            pass
        territories = self.territories()
        self.post("/v1/subscriptionAvailabilities", {"data": {
            "type": "subscriptionAvailabilities",
            "attributes": {"availableInNewTerritories": True},
            "relationships": {
                "subscription": {"data": {"type": "subscriptions", "id": subscription}},
                "availableTerritories": {"data": [{"type": "territories", "id": t} for t in territories]},
            },
        }})
        print(f"  availability: all {len(territories)} territories")

    @staticmethod
    def territory_of(item):
        return ((item.get("relationships") or {}).get("territory") or {}).get("data", {}).get("id")

    def subscription_prices(self, subscription, product):
        """A price in every territory: the base territory's price point and
        Apple's equalized points for it. Territories that already have a price
        keep it."""
        prices, _ = self.all_pages(f"/v1/subscriptions/{subscription}/prices", {"include": "territory"})
        priced = {self.territory_of(price) for price in prices}

        territory = CONFIG["price_territory"]
        base = self.price_point(f"/v1/subscriptions/{subscription}/pricePoints", territory, product["price"])
        equalized, _ = self.all_pages(f"/v1/subscriptionPricePoints/{base['id']}/equalizations",
                                      {"include": "territory"})
        wanted = [(territory, base)] + [(self.territory_of(point), point) for point in equalized]
        missing = [(t, point) for t, point in wanted if t and t not in priced]
        if not missing:
            print(f"  price: set in all {len(wanted)} territories, left alone")
            return
        for t, point in missing:
            self.post("/v1/subscriptionPrices", {"data": {
                "type": "subscriptionPrices",
                "attributes": {"startDate": None, "preserveCurrentPrice": False},
                "relationships": {
                    "subscription": {"data": {"type": "subscriptions", "id": subscription}},
                    "subscriptionPricePoint": {"data": {"type": "subscriptionPricePoints", "id": point["id"]}},
                    "territory": {"data": {"type": "territories", "id": t}},
                },
            }})
        print(f"  price: {base['attributes']['customerPrice']} in {territory}, "
              f"equalized prices set in {len(missing)} territories")

    def free_trial(self, subscription, duration):
        """A free introductory offer of `duration` (e.g. TWO_WEEKS) for new
        subscribers, in every territory the subscription is sold in."""
        offers, _ = self.all_pages(f"/v1/subscriptions/{subscription}/introductoryOffers",
                                   {"include": "territory"})
        offered = {self.territory_of(offer) for offer in offers}
        prices, _ = self.all_pages(f"/v1/subscriptions/{subscription}/prices", {"include": "territory"})
        sold = sorted({self.territory_of(price) for price in prices} - {None})
        missing = [t for t in sold if t not in offered]
        if not missing:
            print(f"  free trial: in all {len(sold)} territories, left alone")
            return
        for t in missing:
            self.post("/v1/subscriptionIntroductoryOffers", {"data": {
                "type": "subscriptionIntroductoryOffers",
                "attributes": {
                    "duration": duration, "offerMode": "FREE_TRIAL",
                    "numberOfPeriods": 1, "startDate": None,
                },
                "relationships": {
                    "subscription": {"data": {"type": "subscriptions", "id": subscription}},
                    "territory": {"data": {"type": "territories", "id": t}},
                },
            }})
        print(f"  free trial: {duration} added in {len(missing)} territories")

    def billing_grace_period(self, app, settings):
        grace = self.get(f"/v1/apps/{app}/subscriptionGracePeriod")["data"]
        wanted = {
            "optIn": True, "sandboxOptIn": True,
            "duration": settings["duration"], "renewalType": settings["renewal_type"],
        }
        if all(grace["attributes"].get(key) == value for key, value in wanted.items()):
            print("Billing grace period: on, as in store.json")
            return
        self.patch(f"/v1/subscriptionGracePeriods/{grace['id']}", {"data": {
            "type": "subscriptionGracePeriods", "id": grace["id"], "attributes": wanted}})
        print(f"Billing grace period: on, {settings['duration']}, {settings['renewal_type']}")


def main():
    try:
        Store(client_from_environment()).run()
    except SyncError as error:
        print(f"::error::{error}")
        return 1
    return 0


if __name__ == "__main__":
    sys.exit(main())
