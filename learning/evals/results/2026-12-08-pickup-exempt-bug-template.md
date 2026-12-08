# pickup: exempt from an eval for the bug template split

playbook: pickup
method-trust: f217daa08c78134ac1a2168053fe86c57089d827a31e83d892f2a2a07247c65f
exempt: this change reaches pickup only through method/playbooks/README.md, whose edit adds bug-template wording to the issue and bug-fix rows; pickup's own row, steps and skills are unchanged and it never files or picks up a bug-template issue, so it cannot do anything differently
