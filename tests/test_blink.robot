*** Test Cases ***
LED Should Blink At One Hertz
    Execute Command              mach create
    Execute Command              machine LoadPlatformDescription @${CURDIR}/../platforms/stm32f4_discovery_full.repl
    Execute Command              sysbus LoadELF @${CURDIR}/../build/firmware.elf

    Create LED Tester            sysbus.gpioPortD.UserLED   defaultTimeout=2

    Assert LED State             false   0

    Start Emulation

    Assert LED State             true
    ${ts}=  Execute Command      machine GetTimeSourceInfo
    Should Contain                ${ts}   Elapsed Virtual Time: 00:00:01.

    Assert LED State             false
    ${ts2}=  Execute Command     machine GetTimeSourceInfo
    Should Contain                ${ts2}  Elapsed Virtual Time: 00:00:02.
