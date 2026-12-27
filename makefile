# Keep Vim's :make default and the existing target names.
.DEFAULT_GOAL := build-debug.sh
tasks := build-debug.sh test.sh swift-test.sh format.sh lint.sh
.PHONY: $(tasks)

$(tasks):
	./script/$@
