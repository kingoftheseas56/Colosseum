# English (US) spell checking

This is a modified copy of the [English Hunspell dictionary distributed by LibreOffice](https://github.com/LibreOffice/dictionaries/tree/79195b017e6d70151337856c59e7d13d311d6630/en). The version of SCOWL and its full copyright and redistribution notices are in [README_en_US.txt](README_en_US.txt). Keep both documents with the dictionary, including its compiled form.

The word list is unchanged. Colosseum removed trailing spaces from four rules in `en_US.aff` and one line of `README_en_US.txt`. Qt WebEngine converts the word list and affix rules into `en_US.bdic` at build time. No Hunspell library code is included here.

The original Git objects at LibreOffice commit `79195b017e6d70151337856c59e7d13d311d6630` are

| File | Upstream blob |
| --- | --- |
| en_US.dic | b41fd203e6daf76934db99dec6572a230516368a |
| en_US.aff | 290acfe87caf0f7ef44cf04dba4cd3b3cf2dbc58 |
| README_en_US.txt | 4585c30cedd1d06508b0a0b488ddbf27c3094cdd |
