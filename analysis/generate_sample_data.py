"""Generate a synthetic influencer-campaign dataset (same 4-sheet schema the dashboard accepts).

The data is simulated (seeded, reproducible); it is NOT real campaign data.
Outputs: data/influencer_campaigns.xlsx (upload it to the dashboard) and data/*.csv.

    python analysis/generate_sample_data.py
"""
from pathlib import Path
import numpy as np
import pandas as pd

rng = np.random.default_rng(7)
OUT = Path(__file__).resolve().parent.parent / "data"
OUT.mkdir(exist_ok=True)

N_INF = 200
platforms = ["Instagram", "YouTube", "Twitter", "Facebook"]
platform_w = [0.40, 0.25, 0.20, 0.15]
platform_conv = {"Instagram": 1.15, "YouTube": 1.30, "Twitter": 0.75, "Facebook": 0.85}   # relative conversion
categories = {"Beauty": ["Skincare Set", "Makeup Essentials"], "Tech": ["Gadget Pro X", "Smart Home Hub"],
              "Fitness": ["Pro-Fit Tracker", "Yoga Mat"], "Food": ["Gourmet Box", "Healthy Snacks"],
              "Lifestyle": ["Travel Pack", "Urban Explorer Kit"]}
price = {"Skincare Set": 45, "Makeup Essentials": 35, "Gadget Pro X": 180, "Smart Home Hub": 120,
         "Pro-Fit Tracker": 90, "Yoga Mat": 30, "Gourmet Box": 55, "Healthy Snacks": 20,
         "Travel Pack": 70, "Urban Explorer Kit": 85}
campaigns = {"Spring Refresh": ("2026-03-01", "2026-04-30"), "Summer Sale": ("2026-05-15", "2026-07-15"),
             "Festive Push": ("2026-09-15", "2026-11-15")}

# --- influencers: log-normal follower counts (many micro, few mega)
followers = np.clip(rng.lognormal(mean=11.0, sigma=1.1, size=N_INF), 3_000, 3_000_000).astype(int)
influencers = pd.DataFrame({
    "ID": np.arange(1, N_INF + 1),
    "Name": [f"Creator_{i:03d}" for i in range(1, N_INF + 1)],
    "Category": rng.choice(list(categories), N_INF),
    "Gender": rng.choice(["Female", "Male"], N_INF, p=[0.55, 0.45]),
    "Follower_Count": followers,
    "Platform": rng.choice(platforms, N_INF, p=platform_w),
})
# engagement rate falls as audience grows (a well-documented pattern)
influencers["_eng"] = np.clip(0.09 * (influencers.Follower_Count / 10_000) ** -0.25 * rng.lognormal(0, 0.3, N_INF), 0.004, 0.2)

posts, tracking, payouts = [], [], []
for _, inf in influencers.iterrows():
    camp_list = rng.choice(list(campaigns), size=rng.integers(1, 4), replace=False)
    for camp in camp_list:
        start, end = pd.to_datetime(campaigns[camp][0]), pd.to_datetime(campaigns[camp][1])
        days = (end - start).days
        n_posts = int(rng.integers(1, 5))
        product = rng.choice(categories[inf.Category])
        for _ in range(n_posts):
            d = start + pd.Timedelta(days=int(rng.integers(0, days)))
            reach = int(inf.Follower_Count * rng.uniform(0.15, 0.6))
            likes = int(reach * inf._eng * rng.uniform(0.7, 1.3))
            comments = int(likes * rng.uniform(0.03, 0.12))
            posts.append([inf.ID, inf.Platform, d.date().isoformat(), f"https://example.com/p/{inf.ID}/{len(posts)}",
                          f"{product} #{camp.replace(' ', '')} #ad", reach, likes, comments])
            # orders arrive over the 7 days after a post
            exp_orders = likes * 0.012 * platform_conv[inf.Platform]
            for k in range(7):
                o = rng.poisson(exp_orders * (0.45 * 0.6 ** k))
                if o:
                    tracking.append([inf.Platform, camp, inf.ID, f"u{rng.integers(10_000, 99_999)}", product,
                                     (d + pd.Timedelta(days=k)).date().isoformat(), int(o),
                                     round(o * price[product] * rng.uniform(0.9, 1.1), 2)])
        # payout: flat per post (scales with followers) or per order
        basis = rng.choice(["Post", "Order"], p=[0.6, 0.4])
        camp_orders = sum(t[6] for t in tracking if t[2] == inf.ID and t[1] == camp)
        if basis == "Post":
            rate = round(25 * (inf.Follower_Count / 1_000) ** 0.85 * rng.uniform(0.8, 1.2))
            total = rate * n_posts
        else:
            rate = round(price[product] * rng.uniform(0.15, 0.3))
            total = rate * camp_orders
        payouts.append([inf.ID, basis, rate, camp_orders, round(total)])

influencers = influencers.drop(columns="_eng")
posts = pd.DataFrame(posts, columns=["Influencer_ID", "Platform", "Date", "URL", "Caption", "Reach", "Likes", "Comments"])
tracking = pd.DataFrame(tracking, columns=["Source", "Campaign", "Influencer_ID", "User_ID", "Product", "Date", "Orders", "Revenue"])
payouts = pd.DataFrame(payouts, columns=["Influencer_ID", "Basis", "Rate", "Orders", "Total_Payout"])

with pd.ExcelWriter(OUT / "influencer_campaigns.xlsx") as xw:
    for name, df in [("influencers", influencers), ("posts", posts), ("tracking_data", tracking), ("payouts", payouts)]:
        df.to_excel(xw, sheet_name=name, index=False)
        df.to_csv(OUT / f"{name}.csv", index=False)
print({n: len(d) for n, d in [("influencers", influencers), ("posts", posts), ("tracking_data", tracking), ("payouts", payouts)]})
