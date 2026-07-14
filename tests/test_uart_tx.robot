*** Variables ***
${UART}     sysbus.usart2
${ELF}      @/home/erke9581/stm32f4discovery_misc_projects/first_renode/build/firmware.elf
${REPL}     @/home/erke9581/stm32f4discovery_misc_projects/first_renode/platforms/stm32f4_discovery_full.repl

*** Test Cases ***
Boot Banner Is Printed
    Execute Command          mach create "tx"
    Execute Command          machine LoadPlatformDescription ${REPL}
    Execute Command          sysbus LoadELF ${ELF}
    Create Terminal Tester   ${UART}    timeout=5
    Start Emulation

    Wait For Line On Uart    === STM32F4DISCOVERY blink demo ===
    Wait For Line On Uart    Type 'rate <period_ms>' + Enter to change blink speed.

Default Blink Period Is 1000 ms Per Toggle
    Execute Command          mach create "timing"
    Execute Command          machine LoadPlatformDescription ${REPL}
    Execute Command          sysbus LoadELF ${ELF}
    Create Terminal Tester   ${UART}    timeout=5
    Start Emulation

    # First toggle (OFF->ON) fires once the half-period (1000ms) has elapsed
    Wait For Line On Uart    blink: LED ON${SPACE*3}period=2000 ms
    ${t1}=                   Execute Command    emulation GetTimeSourceInfo
    Should Contain           ${t1}    Elapsed Virtual Time: 00:00:01

    Wait For Line On Uart    blink: LED OFF${SPACE*2}period=2000 ms
    ${t2}=                   Execute Command    emulation GetTimeSourceInfo
    Should Contain           ${t2}    Elapsed Virtual Time: 00:00:02

    Wait For Line On Uart    blink: LED ON${SPACE*3}period=2000 ms
    ${t3}=                   Execute Command    emulation GetTimeSourceInfo
    Should Contain           ${t3}    Elapsed Virtual Time: 00:00:03
