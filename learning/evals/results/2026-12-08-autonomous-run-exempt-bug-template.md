# autonomous-run: exempt from an eval for the bug template split

playbook: autonomous-run
method-trust: f217daa08c78134ac1a2168053fe86c57089d827a31e83d892f2a2a07247c65f
exempt: this change reaches autonomous-run only through method/playbooks/README.md, whose edit adds bug-template wording to the issue and bug-fix rows; autonomous-run's own row, steps and skills are unchanged and it never files or picks up a bug-template issue, so it cannot do anything differently
