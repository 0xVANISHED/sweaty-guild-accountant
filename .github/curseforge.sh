# curseforge gets just the addon: no scripts, no gif
set -e
rm -r SweatyGuildAccountant_Data* SweatyGuildAccountant/Media
sed -i '/^Media/d' SweatyGuildAccountant/SweatyGuildAccountant.toc
sed -i '/SweatyGuildAccountant_Data/d' .pkgmeta
