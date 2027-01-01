# curseforge gets just the addon: no scripts
set -e
rm -r accountant/SweatyGuildAccountant_Data*
sed -i '/SweatyGuildAccountant_Data/d' accountant/.pkgmeta
