/*++

    Thread-safe emulated GNSS fix data for the sample driver.

--*/

#pragma once

#include "GnssEmulatorIoctl.h"

class CEmulatedLocation
{
public:
    CEmulatedLocation();
    ~CEmulatedLocation();

    NTSTATUS SetLocation(_In_ PGNSS_EMULATOR_LOCATION Location);
    NTSTATUS GetLocation(_Out_ PGNSS_EMULATOR_LOCATION Location);
    void GetFixData(_Out_ PGNSS_FIXDATA GnssFixData);

private:
    CRITICAL_SECTION _Lock;
    GNSS_FIXDATA _FixData;

    static BOOL IsValidCoordinate(_In_ double Latitude, _In_ double Longitude);
    static void BuildFixData(
        _Out_ PGNSS_FIXDATA FixData,
        _In_ double Latitude,
        _In_ double Longitude,
        _In_ double Altitude,
        _In_ ULONG AccuracyMeters
    );
};
