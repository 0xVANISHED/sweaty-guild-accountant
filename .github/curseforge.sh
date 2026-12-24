# curseforge gets just the addon: no scripts
set -e
rm -r SweatyGuildAccountant_Data*
sed -i '/SweatyGuildAccountant_Data/d' .pkgmeta
