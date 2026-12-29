# Earshot, patched test build

An unofficial build of [bdupreez/earshot-ios](https://github.com/bdupreez/earshot-ios), the iOS port of
[HellzYeahh/earshot](https://github.com/HellzYeahh/earshot). Both are MIT licensed; the licence and credits are inside the app.
Not affiliated with Bose.

`earshot.patch` changes four things:
- it tries Bose's encrypted GATT control service first, and falls back to the original L2CAP channel;
- it reads the App Group name from the signature, because SideStore renames the group;
- it uses its own bundle ids and App Group;
- it drops the Wi-Fi entitlement, which a free Apple ID can't sign (the optional Wi-Fi rules won't work).

The GATT framing facts come from [depau/bosectl-android](https://github.com/depau/bosectl-android).
