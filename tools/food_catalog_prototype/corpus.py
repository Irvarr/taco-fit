"""
Generates an FDC-shaped food corpus for the Phase 2 catalogue prototype.

WHY THIS EXISTS
---------------
The real FoodData Central bulk CSVs could not be downloaded in the environment
this prototype was built in: every usda.gov host is blocked by the network
egress proxy, and no reachable mirror carries the bulk files. See
docs/food_nutrient_architecture.md, "Evidence and its limits".

So this module synthesises a corpus with the same *shape* as FDC rather than
its exact contents. What is modelled from published FDC characteristics:

  * the four dataset tiers and their relative sizes
  * nutrient sparsity per tier — lab-analysed foods carry 40-90 nutrients,
    branded label data carries roughly a dozen
  * branded near-duplicate clustering: one product appearing many times under
    slightly different names, sizes and UPCs
  * FDC-style descriptive naming ("Beef, ground, 90% lean meat / 10% fat, raw")
  * portion data present for most generic foods, label servings for branded

What this is therefore valid for: measuring database and index size per row,
query latency at realistic row counts, FTS4 vs FTS5 behaviour, and whether a
ranking/dedup strategy can pull generic foods above branded noise at realistic
ratios. Those are all structural properties.

What it is NOT valid for: claiming an exact byte size or record count for a
real bundled FDC catalogue. Treat every size number as an order-of-magnitude
estimate to be re-measured against real data in Phase 4.

ANCHOR FOODS
------------
The foods the benchmark queries actually target are not generated. They are
hand-specified from published USDA values so search relevance is judged against
real names and real nutrition rather than invented strings. They are marked
`anchor=True`.
"""

from __future__ import annotations

import random
from dataclasses import dataclass, field

# Source tiers, mirroring FDC's dataset split.
SRC_FOUNDATION = "usda_foundation"
SRC_SR_LEGACY = "usda_sr_legacy"
SRC_FNDDS = "usda_fndds"
SRC_BRANDED = "usda_branded"

# Nutrients carried per tier. Lab-analysed foods are richly characterised;
# branded records only carry what appears on the Nutrition Facts panel.
NUTRIENT_COUNT_BY_SOURCE = {
    SRC_FOUNDATION: (40, 90),
    SRC_SR_LEGACY: (35, 50),
    SRC_FNDDS: (45, 65),
    SRC_BRANDED: (8, 14),
}


@dataclass
class Serving:
    description: str
    amount: float
    grams: float | None  # None => human serving with no known gram equivalent
    is_default: bool = False
    source: str = "fdc_portion"


@dataclass
class SourceFood:
    """One record as it would arrive from an FDC dataset, pre-normalisation."""

    source: str
    source_ref: str
    name: str
    brand: str | None = None
    category: str | None = None
    gtin_upc: str | None = None
    # Core nutrients per 100 g.
    kcal: float = 0.0
    protein: float = 0.0
    carb: float = 0.0
    fat: float = 0.0
    fiber: float | None = None
    extended: dict[str, float] = field(default_factory=dict)
    servings: list[Serving] = field(default_factory=list)
    anchor: bool = False


# ---------------------------------------------------------------------------
# Anchor foods — real names and published USDA values.
# ---------------------------------------------------------------------------
# Values are representative published USDA figures per 100 g. They are used to
# validate the domain model against realistic data; they are not a substitute
# for importing the real dataset.

def _anchors() -> list[SourceFood]:
    a: list[SourceFood] = []

    a.append(SourceFood(
        source=SRC_SR_LEGACY, source_ref="171077",
        name="Chicken, broilers or fryers, breast, meat only, raw",
        category="Poultry Products",
        kcal=120.0, protein=22.5, carb=0.0, fat=2.62, fiber=0.0,
        extended={
            "sodium": 45.0, "potassium": 334.0, "cholesterol": 73.0,
            "saturated_fat": 0.68, "monounsaturated_fat": 0.63,
            "polyunsaturated_fat": 0.51, "calcium": 5.0, "iron": 0.37,
            "vitamin_c": 0.0, "sugar": 0.0,
        },
        servings=[
            Serving("1 breast, bone and skin removed", 1.0, 174.0),
            Serving("1 oz", 1.0, 28.35),
        ],
        anchor=True,
    ))

    a.append(SourceFood(
        source=SRC_FOUNDATION, source_ref="747997",
        name="Bananas, ripe and slightly ripe, raw",
        category="Fruits and Fruit Juices",
        kcal=89.0, protein=1.09, carb=22.8, fat=0.33, fiber=2.6,
        extended={
            "sugar": 12.2, "potassium": 358.0, "sodium": 1.0,
            "vitamin_c": 8.7, "calcium": 5.0, "iron": 0.26,
            "saturated_fat": 0.112, "cholesterol": 0.0, "vitamin_a_rae": 3.0,
        },
        servings=[
            Serving("1 medium (7\" to 7-7/8\" long)", 1.0, 118.0),
            Serving("1 cup, sliced", 1.0, 150.0),
            Serving("1 large", 1.0, 136.0),
        ],
        anchor=True,
    ))

    a.append(SourceFood(
        source=SRC_SR_LEGACY, source_ref="169705",
        name="Oats, raw",
        category="Breakfast Cereals",
        kcal=389.0, protein=16.9, carb=66.3, fat=6.9, fiber=10.6,
        extended={
            "sugar": 0.0, "iron": 4.72, "calcium": 54.0, "potassium": 429.0,
            "sodium": 2.0, "saturated_fat": 1.22, "cholesterol": 0.0,
        },
        servings=[Serving("1 cup", 1.0, 156.0), Serving("0.5 cup", 1.0, 78.0)],
        anchor=True,
    ))

    a.append(SourceFood(
        source=SRC_FNDDS, source_ref="2262079",
        name="Oatmeal, cooked, regular, made with water, no fat added",
        category="Cereal Grains and Pasta",
        kcal=71.0, protein=2.5, carb=12.0, fat=1.5, fiber=1.7,
        extended={"sodium": 4.0, "potassium": 70.0, "iron": 0.9, "sugar": 0.3},
        servings=[Serving("1 cup", 1.0, 234.0)],
        anchor=True,
    ))

    a.append(SourceFood(
        source=SRC_SR_LEGACY, source_ref="170890",
        name="Yogurt, Greek, plain, nonfat",
        category="Dairy and Egg Products",
        kcal=59.0, protein=10.2, carb=3.6, fat=0.39, fiber=0.0,
        extended={
            "sugar": 3.24, "calcium": 110.0, "sodium": 36.0,
            "potassium": 141.0, "cholesterol": 5.0, "saturated_fat": 0.117,
        },
        servings=[Serving("1 container (170 g)", 1.0, 170.0),
                  Serving("1 cup", 1.0, 245.0)],
        anchor=True,
    ))

    a.append(SourceFood(
        source=SRC_SR_LEGACY, source_ref="173424",
        name="Egg, whole, raw, fresh",
        category="Dairy and Egg Products",
        kcal=143.0, protein=12.6, carb=0.72, fat=9.51, fiber=0.0,
        extended={
            "cholesterol": 372.0, "sodium": 142.0, "potassium": 138.0,
            "calcium": 56.0, "iron": 1.75, "vitamin_d": 2.0,
            "vitamin_a_rae": 160.0, "saturated_fat": 3.13,
        },
        servings=[Serving("1 large", 1.0, 50.0), Serving("1 cup", 1.0, 243.0)],
        anchor=True,
    ))

    a.append(SourceFood(
        source=SRC_SR_LEGACY, source_ref="171705",
        name="Tortillas, ready-to-bake or -fry, corn",
        category="Baked Products",
        kcal=218.0, protein=5.7, carb=44.6, fat=2.85, fiber=6.3,
        extended={"sodium": 45.0, "calcium": 81.0, "iron": 1.23,
                  "potassium": 186.0, "sugar": 0.88},
        servings=[Serving("1 tortilla, medium (approx 6\" dia)", 1.0, 26.0)],
        anchor=True,
    ))

    a.append(SourceFood(
        source=SRC_SR_LEGACY, source_ref="171706",
        name="Tortillas, ready-to-bake or -fry, flour, refrigerated",
        category="Baked Products",
        kcal=304.0, protein=8.2, carb=51.4, fat=7.0, fiber=3.0,
        extended={"sodium": 663.0, "calcium": 138.0, "iron": 3.2, "sugar": 2.4},
        servings=[Serving("1 tortilla, approx 7-8\" dia", 1.0, 49.0)],
        anchor=True,
    ))

    a.append(SourceFood(
        source=SRC_SR_LEGACY, source_ref="171706b",
        name="Avocados, raw, all commercial varieties",
        category="Fruits and Fruit Juices",
        kcal=160.0, protein=2.0, carb=8.53, fat=14.7, fiber=6.7,
        extended={
            "potassium": 485.0, "sodium": 7.0, "sugar": 0.66,
            "monounsaturated_fat": 9.8, "polyunsaturated_fat": 1.82,
            "saturated_fat": 2.13, "vitamin_c": 10.0, "cholesterol": 0.0,
        },
        servings=[Serving("1 cup, cubes", 1.0, 150.0),
                  Serving("1 avocado", 1.0, 201.0)],
        anchor=True,
    ))

    a.append(SourceFood(
        source=SRC_SR_LEGACY, source_ref="169756",
        name="Rice, white, long-grain, regular, raw, unenriched",
        category="Cereal Grains and Pasta",
        kcal=365.0, protein=7.13, carb=80.0, fat=0.66, fiber=1.3,
        extended={"sodium": 5.0, "potassium": 115.0, "iron": 0.8,
                  "calcium": 28.0, "sugar": 0.12},
        servings=[Serving("1 cup", 1.0, 185.0)],
        anchor=True,
    ))

    a.append(SourceFood(
        source=SRC_SR_LEGACY, source_ref="174032",
        name="Beef, ground, 90% lean meat / 10% fat, raw",
        category="Beef Products",
        kcal=176.0, protein=20.0, carb=0.0, fat=10.0, fiber=0.0,
        extended={
            "cholesterol": 65.0, "sodium": 66.0, "potassium": 318.0,
            "iron": 2.24, "saturated_fat": 3.93, "monounsaturated_fat": 4.4,
        },
        servings=[Serving("1 lb", 1.0, 453.6), Serving("4 oz", 1.0, 113.4)],
        anchor=True,
    ))

    a.append(SourceFood(
        source=SRC_SR_LEGACY, source_ref="168608",
        name="Beef, rib eye steak, boneless, lip-off, separable lean only, raw",
        category="Beef Products",
        kcal=175.0, protein=22.4, carb=0.0, fat=8.7, fiber=0.0,
        extended={"cholesterol": 60.0, "sodium": 52.0, "potassium": 341.0,
                  "iron": 1.9, "saturated_fat": 3.4},
        servings=[Serving("1 steak", 1.0, 280.0)],
        anchor=True,
    ))

    # Branded anchors — these carry GTINs and label servings.
    a.append(SourceFood(
        source=SRC_BRANDED, source_ref="2032443",
        name="Fairlife, Ultra-Filtered Milk, 2% Reduced Fat",
        brand="Fairlife, LLC",
        category="Milk",
        gtin_upc="00811620021401",
        kcal=51.0, protein=5.29, carb=2.35, fat=2.06, fiber=0.0,
        extended={
            "sugar": 2.35, "sodium": 47.0, "calcium": 235.0,
            "cholesterol": 6.0, "saturated_fat": 1.18, "potassium": 235.0,
            "vitamin_d": 1.4, "vitamin_a_rae": 76.0,
        },
        servings=[Serving("1 cup", 1.0, 240.0, source="fdc_label")],
        anchor=True,
    ))

    a.append(SourceFood(
        source=SRC_BRANDED, source_ref="2032444",
        name="Fairlife, Core Power, High Protein Shake, Chocolate",
        brand="Fairlife, LLC",
        category="Dairy Drinks",
        gtin_upc="00811620020022",
        kcal=61.0, protein=7.5, carb=3.75, fat=1.56, fiber=0.0,
        extended={"sugar": 3.44, "sodium": 78.0, "calcium": 250.0,
                  "cholesterol": 6.0, "saturated_fat": 1.09},
        servings=[Serving("1 bottle", 1.0, 340.0, source="fdc_label")],
        anchor=True,
    ))

    a.append(SourceFood(
        source=SRC_BRANDED, source_ref="2100221",
        name="Coca-Cola, Classic",
        brand="The Coca-Cola Company",
        category="Soda",
        gtin_upc="00049000050103",
        kcal=42.0, protein=0.0, carb=10.6, fat=0.0, fiber=0.0,
        extended={"sugar": 10.6, "sodium": 4.0, "potassium": 0.0},
        servings=[Serving("1 can", 1.0, 368.0, source="fdc_label")],
        anchor=True,
    ))

    a.append(SourceFood(
        source=SRC_BRANDED, source_ref="2100222",
        name="Coca-Cola, Coke Zero Sugar",
        brand="The Coca-Cola Company",
        category="Soda",
        gtin_upc="00049000028919",
        kcal=0.0, protein=0.0, carb=0.0, fat=0.0, fiber=0.0,
        extended={"sugar": 0.0, "sodium": 11.0},
        servings=[Serving("1 can", 1.0, 355.0, source="fdc_label")],
        anchor=True,
    ))

    # Deliberately incomplete micronutrient data — a very common branded case.
    a.append(SourceFood(
        source=SRC_BRANDED, source_ref="2455001",
        name="Optimum Nutrition, Gold Standard 100% Whey Protein Powder, Vanilla",
        brand="Glanbia Performance Nutrition",
        category="Protein Supplements",
        gtin_upc="00748927024104",
        kcal=400.0, protein=79.0, carb=10.0, fat=4.0, fiber=0.0,
        extended={"sodium": 430.0, "calcium": 400.0, "cholesterol": 190.0},
        servings=[Serving("1 scoop", 1.0, 30.4, source="fdc_label")],
        anchor=True,
    ))

    # A food whose serving has no known gram equivalent.
    a.append(SourceFood(
        source=SRC_BRANDED, source_ref="2455002",
        name="Chobani, Greek Yogurt, Plain, Whole Milk",
        brand="Chobani, LLC",
        category="Yogurt",
        gtin_upc="00894700010045",
        kcal=97.0, protein=8.8, carb=4.4, fat=5.0, fiber=0.0,
        extended={"sugar": 4.4, "calcium": 106.0, "sodium": 41.0,
                  "cholesterol": 15.0, "saturated_fat": 3.2},
        servings=[
            Serving("1 container", 1.0, None, source="fdc_label"),
            Serving("1 cup", 1.0, 227.0, source="fdc_portion"),
        ],
        anchor=True,
    ))

    return a


# ---------------------------------------------------------------------------
# Bulk filler generation
# ---------------------------------------------------------------------------

_GENERIC_BASES = [
    ("Beef", "Beef Products", ["ground", "chuck", "round", "loin", "brisket",
                               "short ribs", "sirloin", "flank"]),
    ("Pork", "Pork Products", ["loin", "shoulder", "belly", "chop", "tenderloin"]),
    ("Chicken", "Poultry Products", ["breast", "thigh", "drumstick", "wing", "liver"]),
    ("Turkey", "Poultry Products", ["breast", "thigh", "ground", "wing"]),
    ("Fish", "Finfish and Shellfish Products", ["salmon", "tuna", "cod", "tilapia",
                                                "halibut", "sardine", "trout"]),
    ("Cheese", "Dairy and Egg Products", ["cheddar", "mozzarella", "swiss",
                                          "parmesan", "feta", "gouda"]),
    ("Beans", "Legumes and Legume Products", ["black", "kidney", "pinto",
                                              "navy", "garbanzo", "lima"]),
    ("Bread", "Baked Products", ["white", "whole-wheat", "rye", "sourdough",
                                 "pita", "multi-grain"]),
    ("Pasta", "Cereal Grains and Pasta", ["spaghetti", "macaroni", "penne",
                                          "egg noodles", "whole-wheat"]),
    ("Potatoes", "Vegetables and Vegetable Products", ["russet", "red", "white",
                                                       "sweet", "gold"]),
    ("Apples", "Fruits and Fruit Juices", ["raw", "dried", "juice", "sauce"]),
    ("Nuts", "Nut and Seed Products", ["almonds", "walnuts", "cashews",
                                       "pecans", "pistachios", "peanuts"]),
    ("Milk", "Dairy and Egg Products", ["whole", "reduced fat", "lowfat", "nonfat"]),
    ("Rice", "Cereal Grains and Pasta", ["white", "brown", "wild", "basmati"]),
    ("Soup", "Soups, Sauces, and Gravies", ["chicken noodle", "tomato",
                                            "vegetable", "beef barley"]),
]

_GENERIC_QUALIFIERS = [
    "raw", "cooked, boiled", "cooked, roasted", "canned", "frozen",
    "cooked, braised", "dried", "cooked, grilled", "unprepared",
    "cooked, boiled, drained, without salt", "reduced sodium",
]

_BRANDS = [
    "Great Value", "Kroger", "Kirkland Signature", "Trader Joe's", "Whole Foods Market",
    "Nestle", "General Mills", "Kellogg's", "PepsiCo", "The Coca-Cola Company",
    "Kraft Heinz", "Conagra Brands", "Campbell Soup Company", "Tyson Foods",
    "Hormel Foods", "Del Monte Foods", "Dole Food Company", "Unilever",
    "Mondelez Global", "Post Consumer Brands", "Chobani, LLC", "Danone US",
    "Fairlife, LLC", "Blue Diamond Growers", "Frito-Lay", "Hershey Company",
    "Mars Wrigley", "Smucker's", "Bimbo Bakeries", "Pinnacle Foods",
]

_PRODUCT_WORDS = [
    "Granola Bar", "Protein Shake", "Greek Yogurt", "Tortilla Chips", "Salsa",
    "Peanut Butter", "Almond Milk", "Cereal", "Crackers", "Pasta Sauce",
    "Frozen Pizza", "Ice Cream", "Salad Dressing", "Soup", "Energy Drink",
    "Sparkling Water", "Cheese Slices", "Deli Turkey", "Chicken Nuggets",
    "Corn Tortillas", "Flour Tortillas", "Hummus", "Trail Mix", "Oatmeal",
    "Protein Powder", "Bagels", "English Muffins", "Cookies", "Brownies",
    "Fruit Snacks", "Beef Jerky", "Rice Cakes", "Popcorn", "Pretzels",
]

_VARIANTS = [
    "Original", "Reduced Fat", "Fat Free", "Low Sodium", "Organic",
    "Gluten Free", "Vanilla", "Chocolate", "Strawberry", "Unsweetened",
    "Family Size", "Value Pack", "Sea Salt", "Honey", "Cinnamon",
    "Extra Crunchy", "Creamy", "Whole Grain", "Zero Sugar", "Light",
]

_SIZES = ["8 oz", "12 oz", "16 oz", "1 lb", "24 oz", "32 oz", "6 ct", "12 ct",
          "single serve", "2 pack", "5 lb"]

_EXTENDED_POOL = [
    "sugar", "saturated_fat", "monounsaturated_fat", "polyunsaturated_fat",
    "trans_fat", "cholesterol", "sodium", "potassium", "calcium", "iron",
    "vitamin_d", "vitamin_a_rae", "vitamin_c",
]


def _gtin(rng: random.Random) -> str:
    """A GTIN-14 style string with leading zeros preserved."""
    return str(rng.randint(1, 99999999999999)).zfill(14)


def _macros(rng: random.Random) -> tuple[float, float, float, float, float]:
    protein = round(rng.uniform(0, 30), 2)
    fat = round(rng.uniform(0, 35), 2)
    carb = round(rng.uniform(0, 75), 2)
    fiber = round(rng.uniform(0, 12), 2)
    kcal = round(protein * 4 + carb * 4 + fat * 9, 1)
    return kcal, protein, carb, fat, fiber


def _extended_for(source: str, rng: random.Random) -> dict[str, float]:
    lo, hi = NUTRIENT_COUNT_BY_SOURCE[source]
    # The pool of *named* nutrients is smaller than a real FDC nutrient list;
    # scale the count so row-per-food density still matches the real ratio.
    target = rng.randint(lo, hi)
    pool = list(_EXTENDED_POOL)
    rng.shuffle(pool)
    chosen = pool[: min(len(pool), max(1, target * len(_EXTENDED_POOL) // hi))]
    return {n: round(rng.uniform(0, 500), 2) for n in chosen}


def _generic_foods(rng: random.Random, count: int, source: str,
                   start_id: int) -> list[SourceFood]:
    out: list[SourceFood] = []
    for i in range(count):
        base, category, cuts = _GENERIC_BASES[i % len(_GENERIC_BASES)]
        cut = rng.choice(cuts)
        qual = rng.choice(_GENERIC_QUALIFIERS)
        name = f"{base}, {cut}, {qual}"
        kcal, protein, carb, fat, fiber = _macros(rng)
        servings = []
        if rng.random() < 0.85:
            servings.append(Serving("1 cup", 1.0, round(rng.uniform(80, 250), 1)))
        if rng.random() < 0.5:
            servings.append(Serving("1 oz", 1.0, 28.35))
        out.append(SourceFood(
            source=source, source_ref=str(start_id + i), name=name,
            category=category, kcal=kcal, protein=protein, carb=carb,
            fat=fat, fiber=fiber, extended=_extended_for(source, rng),
            servings=servings,
        ))
    return out


def _branded_foods(rng: random.Random, count: int,
                   start_id: int) -> list[SourceFood]:
    """
    Branded records with deliberate near-duplicate clustering.

    Real branded data repeats the same product many times: different package
    sizes, re-submissions by different distributors, and separate UPCs per
    flavour. Roughly two thirds of generated records are duplicate variants of
    a base product, which is what makes generic foods hard to surface.
    """
    out: list[SourceFood] = []
    i = 0
    while len(out) < count:
        brand = rng.choice(_BRANDS)
        product = rng.choice(_PRODUCT_WORDS)
        variant = rng.choice(_VARIANTS)
        kcal, protein, carb, fat, fiber = _macros(rng)

        # One base record plus a cluster of near-identical siblings.
        cluster = rng.choices([1, 2, 3, 5, 8], weights=[35, 25, 20, 15, 5])[0]
        for c in range(cluster):
            if len(out) >= count:
                break
            if c == 0:
                name = f"{brand}, {product}, {variant}"
            else:
                size = rng.choice(_SIZES)
                name = f"{brand}, {product}, {variant}, {size}"
            servings = []
            if rng.random() < 0.9:
                grams = round(rng.uniform(20, 340), 1)
                servings.append(Serving(
                    rng.choice(["1 serving", "1 container", "1 package",
                                "1 bar", "1 cup", "1 bottle"]),
                    1.0,
                    grams if rng.random() < 0.85 else None,
                    source="fdc_label",
                ))
            out.append(SourceFood(
                source=SRC_BRANDED, source_ref=str(start_id + i), name=name,
                brand=brand, category=product,
                gtin_upc=_gtin(rng),
                kcal=kcal + rng.uniform(-2, 2), protein=protein, carb=carb,
                fat=fat, fiber=fiber,
                extended=_extended_for(SRC_BRANDED, rng),
                servings=servings,
            ))
            i += 1
    return out


def build_corpus(branded_count: int, seed: int = 20260829,
                 foundation_count: int = 800,
                 sr_legacy_count: int = 7793,
                 fndds_count: int = 7000) -> list[SourceFood]:
    """
    Assemble a full corpus.

    Generic tier sizes default to published FDC figures where known
    (SR Legacy = 7,793 foods). `branded_count` is the dial used to compare
    bundle strategies.
    """
    rng = random.Random(seed)
    foods = _anchors()
    foods += _generic_foods(rng, foundation_count, SRC_FOUNDATION, 300000)
    foods += _generic_foods(rng, sr_legacy_count, SRC_SR_LEGACY, 400000)
    foods += _generic_foods(rng, fndds_count, SRC_FNDDS, 500000)
    foods += _branded_foods(rng, branded_count, 1000000)
    return foods
