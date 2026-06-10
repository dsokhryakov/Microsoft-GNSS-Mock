/*++

    Vendor IOCTLs for the GNSS location emulator sample.

--*/

#pragma once

#include <gnssdriver.h>

#define GNSS_EMULATOR_IOCTL_VERSION 1

#define IOCTL_GNSS_EMULATOR_SET_LOCATION \
    CTL_CODE(FILE_DEVICE_UNKNOWN, 0x800, METHOD_BUFFERED, FILE_ANY_ACCESS)

#define IOCTL_GNSS_EMULATOR_GET_LOCATION \
    CTL_CODE(FILE_DEVICE_UNKNOWN, 0x801, METHOD_BUFFERED, FILE_ANY_ACCESS)

typedef struct _GNSS_EMULATOR_LOCATION
{
    ULONG Size;
    ULONG Version;
    double Latitude;
    double Longitude;
    double Altitude;
    ULONG AccuracyMeters;
} GNSS_EMULATOR_LOCATION, *PGNSS_EMULATOR_LOCATION;

static_assert(sizeof(GNSS_EMULATOR_LOCATION) == 40, "GNSS_EMULATOR_LOCATION size mismatch");
