SRC_NAME := taistamp
SRC      := $(SRC_NAME).mmark
NAME     := draft-mery-nagy-$(SRC_NAME)
# the revision being released, or released last, without a leading zero
N        := 1

# revision N and the one after it, in two digits, and revision N's tag
REV  := $(shell printf '%02d' $(N))
NEXT := $(shell printf '%02d' $$(($(N) + 1)))
TAG  := $(NAME)-$(REV)

# title_edit,<key>,<value>: a sed expression setting <key> in the title
# block, between the %%% lines
title_edit = -e '/^%%%$$/,/^%%%$$/s|^$(1) = .*|$(1) = $(2)|'

# the time of this make run, as the title block's date
NOW := $(shell date -u +%Y-%m-%dT%H:%M:%SZ)

# git looks for a repository in this directory, not in one around it,
# which would answer for another tree
GIT := GIT_CEILING_DIRECTORIES='$(abspath $(CURDIR)/..)' git

# the commit revision N's tag points at, and this commit; each empty when
# there is none, as before revision N's release or outside a repository
TAGGED := $(shell $(GIT) rev-parse -q --verify \
	'refs/tags/$(TAG)^{commit}' 2>/dev/null)
HEAD   := $(shell $(GIT) rev-parse -q --verify HEAD 2>/dev/null)

# a build at revision N's tag, with $(SRC) as committed, is that release;
# any other build is a pre-release, of revision N until its tag exists and
# of the next revision after
ifeq ($(TAGGED),)
DRAFT := $(NAME)-pre-$(REV)
else ifneq ($(TAGGED),$(HEAD))
DRAFT := $(NAME)-pre-$(NEXT)
else
# at the tag, any change to $(SRC); a git status that fails stops make,
# after git's own message
CHANGED := $(shell $(GIT) --no-optional-locks status \
	--porcelain -- $(SRC) || echo FAILED)
ifeq ($(CHANGED),FAILED)
$(error git status failed in a checkout at $(TAG))
else ifeq ($(CHANGED),)
DRAFT := $(TAG)
else
DRAFT := $(NAME)-pre-$(NEXT)
endif
endif

XML     := $(DRAFT).xml
TXT     := $(DRAFT).txt
HTML    := $(DRAFT).html

XML2RFC := xml2rfc

MMARK_URL := github.com/mmarkdown/mmark/v2@v2.2.48
MMARK ?= $(call installed_or_run,mmark,go run $(MMARK_URL))

CSPELL_PKG := cspell@10.4.0
CSPELL ?= $(call installed_or_run,cspell,npx --yes $(CSPELL_PKG))

IDNITS_PKG := @ietf-tools/idnits@3.3.0
IDNITS ?= $(call installed_or_run,idnits,npx --yes --package=$(IDNITS_PKG) idnits)
IDNITS_FLAGS := --fail-on warnings

ACTIONLINT_URL := github.com/rhysd/actionlint/cmd/actionlint@v1.7.12
ACTIONLINT ?= $(call installed_or_run,actionlint,go run $(ACTIONLINT_URL))

# check_tool,<binary>,<install hint>
check_tool = command -v $(1) >/dev/null 2>&1 || \
	{ echo "$(1) not found. $(2)" >&2; exit 1; }

# installed_or_run,<binary>,<command>: <binary> when installed, else <command>
installed_or_run = $(if $(shell command -v $(1) 2>/dev/null),$(1),$(2))

.PHONY: all build check lint spell whitespace idnits actionlint clean update-date

all: build check

build: $(TXT) $(HTML)

# the release commit's title block: revision N's name, dated now; an
# edit that matched no line stops make
update-date:
	@test -z '$(TAGGED)' || \
		{ echo "$(TAG) already exists: set N to the revision being released" >&2; \
		exit 1; }
	sed -i $(call title_edit,date,$(NOW)) \
		$(call title_edit,value,"$(TAG)") $(SRC)
	@grep -qxF 'date = $(NOW)' $(SRC) || \
		{ echo "$(SRC) is not dated $(NOW)" >&2; exit 1; }
	@grep -qxF 'value = "$(TAG)"' $(SRC) || \
		{ echo "$(SRC) is not named $(TAG)" >&2; exit 1; }

# mmark takes the name and the date from its input, so it reads a copy of
# $(SRC) under the draft's name: a release's as committed, a
# pre-release's with its name, dated when built; a copy whose date edit
# matched no line stays in $@~
$(DRAFT).mmark: $(SRC)
ifeq ($(DRAFT),$(TAG))
	cp $< $@
else
	sed $(call title_edit,date,$(NOW)) \
		$(call title_edit,value,"$(DRAFT)") $< > $@~
	@grep -qxF 'date = $(NOW)' $@~ || \
		{ echo "$@~ is not dated $(NOW)" >&2; exit 1; }
	mv $@~ $@
endif

# make removes the copy at the end of the run that made it
.INTERMEDIATE: $(DRAFT).mmark

# a draft whose name is not $(DRAFT), as when a release commit carries
# another name or the name edit matched no line, stays in $(XML)~
$(XML): $(DRAFT).mmark
	$(MMARK) $< > $@~
	@grep -qF 'docName="$(DRAFT)"' $@~ || \
		{ echo "$@~ is not named $(DRAFT)" >&2; exit 1; }
	mv $@~ $@

$(TXT): $(XML)
	@$(call check_tool,$(XML2RFC),Install: pip install xml2rfc==3.35.0)
	$(XML2RFC) --text -o $@ $<

$(HTML): $(XML)
	@$(call check_tool,$(XML2RFC),Install: pip install xml2rfc==3.35.0)
	$(XML2RFC) --html -o $@ $<

check: lint idnits

lint: spell whitespace

spell:
	$(CSPELL) --no-progress $(SRC)

whitespace:
	@grep -Pn '\s+$$' $(SRC) && { echo "trailing whitespace found"; exit 1; } || true
	@grep -Pn '\t' $(SRC) && { echo "tabs found"; exit 1; } || true
	@grep -Pn '\r' $(SRC) && { echo "CRLF line endings found"; exit 1; } || true

idnits: $(TXT)
	$(IDNITS) $(IDNITS_FLAGS) $<

actionlint:
	$(ACTIONLINT)

clean:
	rm -f $(NAME)-*.mmark $(NAME)-*.xml $(NAME)-*.txt $(NAME)-*.html \
		$(NAME)-*~

