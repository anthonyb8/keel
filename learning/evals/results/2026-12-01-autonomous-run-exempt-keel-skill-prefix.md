# autonomous-run: exempt from an eval for prefixing every keel skill with keel-

playbook: autonomous-run
method-trust: 14d825a4fd745b5dda186af52a4f962f39238f4681e0f568d1b4b12d29288b2d
exempt: only the names of the skills changed, each /<name> becoming /keel-<name> with every reference updated to match; no step, skill or rule asks for anything different, and the test suite passes on the renamed tree
