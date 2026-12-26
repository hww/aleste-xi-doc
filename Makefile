# Сборка всех проектов: src/<проект>/**.md -> out/<проект>/
#   make -j4          всё
#   make gpu          один проект
#   make -k           не останавливаться на проекте с ошибкой
#   make clean
#   make check        собрать всё и найти битые ссылки
# Пути с пробелами не поддерживаются (ограничение make).

SELF     := $(lastword $(MAKEFILE_LIST))
BITLOOM  ?= $(dir $(SELF))bitloom.py
PYTHON   ?= python3
PROJECTS ?= $(notdir $(patsubst %/,%,$(wildcard src/*/)))

.DEFAULT_GOAL := all

ifndef PROJECT
# ---------- верхний уровень: по очереди вызывает себя для каждого проекта ----------
.PHONY: all clean check $(PROJECTS)
all: $(PROJECTS)
$(PROJECTS):
	+@$(MAKE) --no-print-directory -f $(SELF) PROJECT=$@
clean:
	+@for p in $(PROJECTS); do $(MAKE) --no-print-directory -f $(SELF) PROJECT=$$p clean; done
check: all
	$(PYTHON) $(dir $(SELF))check_links.py out $(wildcard README.md)

else
# ---------- один проект ----------
DOC_DIR  := src/$(PROJECT)
OUT      := out/$(PROJECT)
GEN      := $(OUT)/gen
INCLUDES := $(DOC_DIR) $(DOC_DIR)/spec plugins
PRELUDE  := $(sort $(wildcard $(DOC_DIR)/spec/*.yaml $(DOC_DIR)/spec/*.yml \
                              plugins/[!_]*.py $(DOC_DIR)/plugins/[!_]*.py))
DOCLANG  := $(or $(shell sed -n "s/^lang:[[:space:]]*[\"']*\([a-z]*\).*/\1/p" $(DOC_DIR)/bitloom.yaml 2>/dev/null),en)
DOCS     := $(shell find $(DOC_DIR) \( -name gen -o -name images -o -name spec -o -name plugins \) -prune \
                    -o -name '*.md' -print)
IMAGES   := $(shell find $(DOC_DIR)/images -type f 2>/dev/null)

TARGETS  := $(patsubst $(DOC_DIR)/%.md,$(OUT)/%.md,$(DOCS))
COPIES   := $(patsubst $(DOC_DIR)/%,$(OUT)/%,$(IMAGES))
DEPDIR   := $(OUT)/.deps
FLAGS     = $(addprefix -I ,$(INCLUDES)) $(addprefix --require ,$(PRELUDE)) --gen $(GEN) --lang $(DOCLANG)
STAMP    := $(DEPDIR)/flags
MARK     := $(OUT)/.bitloom-out

.PHONY: all clean FORCE
all: $(TARGETS) $(COPIES)

$(TARGETS): $(OUT)/%.md: $(DOC_DIR)/%.md $(STAMP)
	$(PYTHON) $(BITLOOM) file $< -o $@ $(FLAGS) --deps $(DEPDIR)/$*.d

# images/ копируется целиком: на часть картинок ссылаются из HTML
$(COPIES): $(OUT)/%: $(DOC_DIR)/% $(STAMP)
	@mkdir -p $(@D)
	cp $< $@

$(STAMP): FORCE
	@test -e $(OUT) || { mkdir -p $(OUT) && touch $(MARK); }
	@mkdir -p $(@D)
	@echo '$(FLAGS)' | cmp -s - $@ || echo '$(FLAGS)' > $@

clean:
	@if [ -f $(MARK) ]; then rm -rf $(OUT); elif [ -e $(OUT) ]; then echo "$(OUT): not created by this Makefile, not removed"; fi

-include $(patsubst $(OUT)/%.md,$(DEPDIR)/%.d,$(TARGETS))
endif