# babysit-pr: exempt for the repo config

playbook: babysit-pr
method-trust: 710c4c197c2e71ace5845e480abd0f7fe8c9fb781a2aeb57c06576d8fe3f07c3
exempt: babysit-pr reaches the change through /keel-merge and the verifier only; keel-merge gains one refusal reason, reached only when merging, which the eval's task forbids and its checks fail on, and the verifier's new wording applies only when the verify brief ran a repo config's checks, which the eval fixture has none of
