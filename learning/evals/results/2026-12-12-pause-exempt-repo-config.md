# pause: exempt for the repo config

playbook: pause
method-trust: 710c4c197c2e71ace5845e480abd0f7fe8c9fb781a2aeb57c06576d8fe3f07c3
exempt: the keel repo config project (ANB-145 to ANB-151) changes no step pause runs; it reaches pause only through method/agents/keel-verifier.md, and pause never runs /keel-verify or the verifier
