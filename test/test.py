import cocotb
from cocotb.clock import Clock
from cocotb.triggers import ClockCycles

async def load_instruction(dut, word_16bit):
    """Shifts a 16-bit instruction MSB-first into the loader."""
    for i in range(15, -1, -1):
        bit = (word_16bit >> i) & 1
        # ui_in[0] = load_en (1), ui_in[1] = load_clk (0), ui_in[2] = load_data
        dut.ui_in.value = (bit << 2) | (0 << 1) | 1
        await ClockCycles(dut.clk, 3)  # Keep load_clk low long enough for 2-FF sync
        dut.ui_in.value = (bit << 2) | (1 << 1) | 1  # Rising edge
        await ClockCycles(dut.clk, 3)

@cocotb.test()
async def test_toy_emulator(dut):
    # Start a 50 MHz clock (20 ns period)
    clock = Clock(dut.clk, 20, units="ns")
    cocotb.start_soon(clock.start())

    # Reset
    dut.ena.value = 1
    dut.ui_in.value = 0
    dut.uio_in.value = 0
    dut.rst_n.value = 0
    await ClockCycles(dut.clk, 5)
    dut.rst_n.value = 1
    await ClockCycles(dut.clk, 2)

    # Program: (pin_value << 15) | cycles
    program = [
        (1 << 15) | 5,   # imem[0]: HIGH for 5 cycles
        (0 << 15) | 5,   # imem[1]: LOW  for 5 cycles
        (1 << 15) | 10,  # imem[2]: HIGH for 10 cycles
        (0 << 15) | 10,  # imem[3]: LOW  for 10 cycles
    ]

    # Enter load mode and send all 4 instructions
    dut.ui_in.value = 1
    await ClockCycles(dut.clk, 2)
    for instr in program:
        await load_instruction(dut, instr)

    # Drop load_en to 0 to start running!
    dut.ui_in.value = 0
    await ClockCycles(dut.clk, 2)  # Wait 1-2 cycles for execution to start

    # Verify imem[0] (HIGH for 5 cycles)
    tx_val = dut.uo_out.value.integer & 1
    assert tx_val == 1, f"Expected HIGH (1) for imem[0], got {tx_val}"
    await ClockCycles(dut.clk, 5)

    # Verify imem[1] (LOW for 5 cycles)
    tx_val = dut.uo_out.value.integer & 1
    assert tx_val == 0, f"Expected LOW (0) for imem[1], got {tx_val}"
    await ClockCycles(dut.clk, 5)

    # Verify imem[2] (HIGH for 10 cycles)
    tx_val = dut.uo_out.value.integer & 1
    assert tx_val == 1, f"Expected HIGH (1) for imem[2], got {tx_val}"
    dut._log.info("Toy emulator successfully toggled uo_out[0] with programmable timing!")
