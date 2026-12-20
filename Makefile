# ecp5-JTAGG simulation targets (Icarus Verilog)
IVERILOG ?= iverilog
IVFLAGS  = -g2012 -DSIM -I tb
VVP      ?= vvp
BUILD    ?= out

RTL = rtl/ecp5_jtagg_debug.v rtl/datapath_ila_bram.v rtl/ecp5_jtagg_ila.v

.PHONY: sim sim_debug sim_ila sim_integration lint clean

sim: sim_debug sim_ila sim_integration

.PHONY: coverage

# ---- RTL line coverage over the full sim suite -----------------------------
# Verilator --coverage-line builds+runs every sim TB, merges the databases
# and reports per-module RTL line coverage.  Exits 1 if anything is
# uncovered (the unreachable-by-design lines are waived in the RTL with
# coverage_off pragmas -- see rtl/ecp5_jtagg_ila.v).
coverage:
	sh scripts/coverage.sh

$(BUILD):
	mkdir -p $(BUILD)

sim_debug: | $(BUILD)
	$(IVERILOG) $(IVFLAGS) -o $(BUILD)/tb_ecp5_jtagg_debug \
		tb/tb_ecp5_jtagg_debug.v rtl/ecp5_jtagg_debug.v
	$(VVP) $(BUILD)/tb_ecp5_jtagg_debug

sim_ila: | $(BUILD)
	$(IVERILOG) $(IVFLAGS) -o $(BUILD)/tb_datapath_ila_bram \
		tb/tb_datapath_ila_bram.v rtl/datapath_ila_bram.v
	$(VVP) $(BUILD)/tb_datapath_ila_bram
	$(IVERILOG) $(IVFLAGS) -o $(BUILD)/tb_datapath_ila_bram_params \
		tb/tb_datapath_ila_bram_params.v rtl/datapath_ila_bram.v
	$(VVP) $(BUILD)/tb_datapath_ila_bram_params
	$(IVERILOG) $(IVFLAGS) -o $(BUILD)/tb_datapath_ila_bram_rand \
		tb/tb_datapath_ila_bram_rand.v rtl/datapath_ila_bram.v
	$(VVP) $(BUILD)/tb_datapath_ila_bram_rand +SEED=1 +ROUNDS=100
	$(VVP) $(BUILD)/tb_datapath_ila_bram_rand +SEED=987654 +ROUNDS=100
	$(IVERILOG) $(IVFLAGS) -DCFG_DEPTH=8 -DCFG_POST=7 -DCFG_PRE=8 \
		-o $(BUILD)/tb_ila_rand_small \
		tb/tb_datapath_ila_bram_rand.v rtl/datapath_ila_bram.v
	$(VVP) $(BUILD)/tb_ila_rand_small +SEED=4242 +ROUNDS=100
	$(IVERILOG) $(IVFLAGS) -DCFG_DEPTH=64 -DCFG_POST=1 -DCFG_PRE=0 \
		-o $(BUILD)/tb_ila_rand_wide \
		tb/tb_datapath_ila_bram_rand.v rtl/datapath_ila_bram.v
	$(VVP) $(BUILD)/tb_ila_rand_wide +SEED=777 +ROUNDS=100
	$(IVERILOG) $(IVFLAGS) -DCFG_DEPTH=2 -DCFG_POST=1 -DCFG_PRE=1 \
		-o $(BUILD)/tb_ila_rand_min \
		tb/tb_datapath_ila_bram_rand.v rtl/datapath_ila_bram.v
	$(VVP) $(BUILD)/tb_ila_rand_min +SEED=99 +ROUNDS=100
	@for bad in BAD_DEPTH BAD_DEPTH1 BAD_POST BAD_POST_NEG BAD_PRE_MIN BAD_PRE_NEG; do \
		$(IVERILOG) $(IVFLAGS) -D$$bad -o $(BUILD)/tb_ila_guard \
			tb/tb_datapath_ila_bram_guard.v rtl/datapath_ila_bram.v || \
			{ echo "FAIL guard $$bad compile error"; exit 1; }; \
		if $(VVP) $(BUILD)/tb_ila_guard > $(BUILD)/guard.log 2>&1; then \
			echo "FAIL guard $$bad did not fire"; cat $(BUILD)/guard.log; exit 1; \
		else \
			echo "PASS guard $$bad: $$(grep -o 'datapath_ila_bram:.*' $(BUILD)/guard.log | head -1)"; \
		fi; \
	done

sim_integration: | $(BUILD)
	$(IVERILOG) $(IVFLAGS) -o $(BUILD)/tb_ecp5_jtagg_ila \
		tb/tb_ecp5_jtagg_ila.v $(RTL)
	$(VVP) $(BUILD)/tb_ecp5_jtagg_ila
	$(IVERILOG) $(IVFLAGS) -o $(BUILD)/tb_ecp5_jtagg_ila_rand \
		tb/tb_ecp5_jtagg_ila_rand.v $(RTL)
	$(VVP) $(BUILD)/tb_ecp5_jtagg_ila_rand +SEED=1 +ROUNDS=12
	$(VVP) $(BUILD)/tb_ecp5_jtagg_ila_rand +SEED=271828 +ROUNDS=12
	$(IVERILOG) $(IVFLAGS) -DCFG_DEPTH=32 -DCFG_POST=6 -DCFG_PRE=6 \
		-DCFG_CHANNELS=3 -o $(BUILD)/tb_jtagg_ila_rand_cfg \
		tb/tb_ecp5_jtagg_ila_rand.v $(RTL)
	$(VVP) $(BUILD)/tb_jtagg_ila_rand_cfg +SEED=424242 +ROUNDS=8
	$(IVERILOG) $(IVFLAGS) -DCFG_DEPTH=16 -DCFG_POST=0 -DCFG_PRE=1 \
		-o $(BUILD)/tb_jtagg_ila_rand_w1 \
		tb/tb_ecp5_jtagg_ila_rand.v $(RTL)
	$(VVP) $(BUILD)/tb_jtagg_ila_rand_w1 +SEED=606 +ROUNDS=8
	$(VVP) $(BUILD)/tb_jtagg_ila_rand_w1 +SEED=77 +ROUNDS=8
	$(IVERILOG) $(IVFLAGS) -DCFG_DEPTH=512 -DCFG_POST=64 -DCFG_PRE=128 \
		-o $(BUILD)/tb_jtagg_ila_rand_deep \
		tb/tb_ecp5_jtagg_ila_rand.v $(RTL)
	$(VVP) $(BUILD)/tb_jtagg_ila_rand_deep +SEED=512512 +ROUNDS=2
	$(IVERILOG) $(IVFLAGS) -DCFG_DEPTH=64 -DCFG_POST=1 -DCFG_PRE=0 \
		-DCFG_CHANNELS=2 -o $(BUILD)/tb_jtagg_ila_rand_pre0 \
		tb/tb_ecp5_jtagg_ila_rand.v $(RTL)
	$(VVP) $(BUILD)/tb_jtagg_ila_rand_pre0 +SEED=7919 +ROUNDS=12
	$(VVP) $(BUILD)/tb_jtagg_ila_rand_pre0 +SEED=31337 +ROUNDS=12

lint:
	# -Wfuture-PROCASSINIT: CI verilator 5.020 predates the PROCASSINIT
	# code used in the RTL pragmas; this lets old verilator accept them
	# (no-op on versions that know the code).
	verilator --lint-only -Wall -DSIM -Wfuture-PROCASSINIT --top-module ecp5_jtagg_ila $(RTL)

clean:
	rm -rf $(BUILD)
