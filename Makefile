.PHONY: clean test test-schema test-xml test-json test-invalid test-fresh test-roundtrip

CT = cmftool
NT = niemtran
XV = xmllint
JV = check-jsonschema

XSD_FILES :=  $(shell find model.xsd -type f -name '*.xsd')
XML_FILES :=  $(wildcard examples/*.xml)
JSON_FILES := $(patsubst %.xml,%.json,$(XML_FILES))
BAD_XML   :=  $(wildcard tests/invalid/*.xml)
BAD_JSON  :=  $(wildcard tests/invalid/*.json)

JV_FOUND := $(shell command -v $(JV) 2>/dev/null)
DIFF = diff --strip-trailing-cr
TESTDIR = .test-out

all: cmf json model.ttl message.json message.xsd
cmf: model.cmf

model.cmf : $(XSD_FILES)
	$(CT) x2m -o model.cmf model.xsd/request.xsd

model.ttl : model.cmf
	$(CT) m2r model.cmf > model.ttl

message.json : model.cmf
	$(CT) m2jmsg -o message.json model.cmf

message.xsd : model.cmf
	rm -rf message.xsd
	$(CT) m2xmsg -o message.xsd model.cmf

json:	message.xsd $(JSON_FILES)

examples/%.json: examples/%.xml model.cmf
	$(NT) x2j -c -f -o $@ model.cmf $<

test: test-schema test-xml test-json test-invalid test-fresh test-roundtrip
	@echo "All tests passed."

# The schema documents are well-formed XML
# (cmftool mval would also check model.cmf here, but mval in 1.1-alpha.7 cannot
# load its bundled CMF schema; model.cmf is still exercised by every other target)
test-schema: message.xsd
	$(XV) --noout $(XSD_FILES)
	find message.xsd -type f -name '*.xsd' -exec $(XV) --noout {} +

# The XML message examples validate against both the model schema and the message schema
test-xml: message.xsd
	$(XV) --noout --schema message.xsd/request.xsd $(XML_FILES)
	$(XV) --noout --schema model.xsd/request.xsd $(XML_FILES)

# The JSON message examples validate against the JSON message schema
test-json: message.json $(JSON_FILES)
ifneq ($(JV_FOUND),)
	$(JV) --schemafile message.json $(JSON_FILES)
else
	@echo "SKIPPED test-json: $(JV) not found (install check-jsonschema, or set JV to another JSON Schema validator)"
endif

# The deliberately-broken messages in tests/invalid are rejected
test-invalid: message.xsd message.json
	@for f in $(BAD_XML); do \
		if $(XV) --noout --schema message.xsd/request.xsd $$f 2>/dev/null; then \
			echo "FAIL: $$f validated but should be rejected"; exit 1; \
		fi; \
		echo "rejected as expected: $$f"; \
	done
ifneq ($(JV_FOUND),)
	@for f in $(BAD_JSON); do \
		if $(JV) --schemafile message.json $$f >/dev/null 2>&1; then \
			echo "FAIL: $$f validated but should be rejected"; exit 1; \
		fi; \
		echo "rejected as expected: $$f"; \
	done
else
	@echo "SKIPPED JSON half of test-invalid: $(JV) not found (install check-jsonschema, or set JV to another JSON Schema validator)"
endif

# The committed generated artifacts match what the current tools generate
test-fresh: model.cmf model.ttl message.json message.xsd $(JSON_FILES)
	rm -rf $(TESTDIR)/regen
	mkdir -p $(TESTDIR)/regen/examples
	$(CT) x2m -o $(TESTDIR)/regen/model.cmf model.xsd/request.xsd
	$(DIFF) model.cmf $(TESTDIR)/regen/model.cmf
	$(CT) m2r -o $(TESTDIR)/regen/model.ttl model.cmf
	$(DIFF) model.ttl $(TESTDIR)/regen/model.ttl
	$(CT) m2jmsg -o $(TESTDIR)/regen/message.json model.cmf
	$(DIFF) message.json $(TESTDIR)/regen/message.json
	$(CT) m2xmsg -o $(TESTDIR)/regen/message.xsd model.cmf
	$(DIFF) -r message.xsd $(TESTDIR)/regen/message.xsd
	@for f in $(XML_FILES); do \
		$(NT) x2j -c -o $(TESTDIR)/regen/$${f%.xml}.json model.cmf $$f || exit 1; \
		$(DIFF) $${f%.xml}.json $(TESTDIR)/regen/$${f%.xml}.json || exit 1; \
	done

# Each example round-trips XML -> JSON -> XML -> JSON without change,
# and the round-tripped XML still validates against the message schema
test-roundtrip: model.cmf message.xsd
	rm -rf $(TESTDIR)/rt
	mkdir -p $(TESTDIR)/rt
	@for f in $(XML_FILES); do \
		b=$$(basename $$f .xml); \
		$(NT) x2j -c -o $(TESTDIR)/rt/$$b.json model.cmf $$f || exit 1; \
		$(NT) j2x -o $(TESTDIR)/rt/$$b.xml model.cmf $(TESTDIR)/rt/$$b.json || exit 1; \
		$(XV) --noout --schema message.xsd/request.xsd $(TESTDIR)/rt/$$b.xml || exit 1; \
		$(NT) x2j -c -o $(TESTDIR)/rt/$$b.roundtrip.json model.cmf $(TESTDIR)/rt/$$b.xml || exit 1; \
		$(DIFF) $(TESTDIR)/rt/$$b.json $(TESTDIR)/rt/$$b.roundtrip.json || exit 1; \
	done

clean:
	rm -rf message.json message.xsd model.cmf model.ttl examples/*.json $(TESTDIR)
