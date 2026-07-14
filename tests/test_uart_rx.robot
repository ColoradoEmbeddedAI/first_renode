*** Variables ***
${UART}     sysbus.usart2
${ELF}      @/home/erke9581/stm32f4discovery_misc_projects/first_renode/build/firmware.elf
${REPL}     @/home/erke9581/stm32f4discovery_misc_projects/first_renode/platforms/stm32f4_discovery_full.repl

*** Keywords ***
Send Line
    [Arguments]    ${line}
    ${chars}=    Evaluate    list($line)
    FOR    ${ch}    IN    @{chars}
        Write Char On Uart    ${ch}
    END
    Write Char On Uart    \n

*** Test Cases ***
Rate Command Changes Blink Period
    Execute Command          mach create "rx"
    Execute Command          machine LoadPlatformDescription ${REPL}
    Execute Command          sysbus LoadELF ${ELF}
    Create Terminal Tester   ${UART}    timeout=5
    Start Emulation

    Wait For Line On Uart    Example: rate 2000

    Send Line                rate 500
    Wait For Line On Uart    OK: period=500 ms

    # After "rate 500" the half-period is 250ms; the firmware must keep blinking
    Wait For Line On Uart    blink: LED
    Wait For Line On Uart    blink: LED

Rate Command Rejects Out Of Range Value
    Execute Command          mach create "rx2"
    Execute Command          machine LoadPlatformDescription ${REPL}
    Execute Command          sysbus LoadELF ${ELF}
    Create Terminal Tester   ${UART}    timeout=5
    Start Emulation

    Wait For Line On Uart    Example: rate 2000

    Send Line                rate 99999
    Wait For Line On Uart    ERR: range 200-20000 ms

    Send Line                rate abc
    Wait For Line On Uart    ERR: 'rate' needs a number

    Send Line                bogus
    Wait For Line On Uart    ERR: unknown command.

    # firmware must survive malformed input and keep blinking
    Wait For Line On Uart    blink: LED
