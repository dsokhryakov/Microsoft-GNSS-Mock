/*++

    Thread-safe emulated GNSS fix data for the sample driver.

--*/

#include "precomp.h"
#include "Defaults.h"
#include "EmulatedLocation.h"

CEmulatedLocation::CEmulatedLocation()
{
    InitializeCriticalSection(&_Lock);
    _FixData = g_DefaultGnssFixData;
}

CEmulatedLocation::~CEmulatedLocation()
{
    DeleteCriticalSection(&_Lock);
}

BOOL
CEmulatedLocation::IsValidCoordinate(
    _In_ double Latitude,
    _In_ double Longitude
)
{
    return (Latitude >= c_MinimumLatitude && Latitude <= c_MaximumLatitude &&
            Longitude >= c_MinimumLongitude && Longitude <= c_MaximumLongitude);
}

void
CEmulatedLocation::BuildFixData(
    _Out_ PGNSS_FIXDATA FixData,
    _In_ double Latitude,
    _In_ double Longitude,
    _In_ double Altitude,
    _In_ ULONG AccuracyMeters
)
{
    *FixData = g_DefaultGnssFixData;
    FixData->BasicData.Latitude = Latitude;
    FixData->BasicData.Longitude = Longitude;
    FixData->BasicData.Altitude = Altitude;
    FixData->AccuracyData.HorizontalAccuracy = AccuracyMeters;
}

NTSTATUS
CEmulatedLocation::SetLocation(
    _In_ PGNSS_EMULATOR_LOCATION Location
)
{
    if (Location == nullptr ||
        Location->Size < sizeof(GNSS_EMULATOR_LOCATION) ||
        Location->Version != GNSS_EMULATOR_IOCTL_VERSION)
    {
        return STATUS_INVALID_PARAMETER;
    }

    if (!IsValidCoordinate(Location->Latitude, Location->Longitude))
    {
        return STATUS_INVALID_PARAMETER;
    }

    ULONG accuracy = Location->AccuracyMeters;
    if (accuracy == 0)
    {
        accuracy = g_DefaultGnssFixData.AccuracyData.HorizontalAccuracy;
    }

    EnterCriticalSection(&_Lock);
    BuildFixData(&_FixData, Location->Latitude, Location->Longitude, Location->Altitude, accuracy);
    LeaveCriticalSection(&_Lock);

    return STATUS_SUCCESS;
}

NTSTATUS
CEmulatedLocation::GetLocation(
    _Out_ PGNSS_EMULATOR_LOCATION Location
)
{
    if (Location == nullptr)
    {
        return STATUS_INVALID_PARAMETER;
    }

    EnterCriticalSection(&_Lock);

    Location->Size = sizeof(GNSS_EMULATOR_LOCATION);
    Location->Version = GNSS_EMULATOR_IOCTL_VERSION;
    Location->Latitude = _FixData.BasicData.Latitude;
    Location->Longitude = _FixData.BasicData.Longitude;
    Location->Altitude = _FixData.BasicData.Altitude;
    Location->AccuracyMeters = _FixData.AccuracyData.HorizontalAccuracy;

    LeaveCriticalSection(&_Lock);

    return STATUS_SUCCESS;
}

void
CEmulatedLocation::GetFixData(
    _Out_ PGNSS_FIXDATA GnssFixData
)
{
    EnterCriticalSection(&_Lock);
    memcpy_s(GnssFixData, sizeof(GNSS_FIXDATA), &_FixData, sizeof(_FixData));
    LeaveCriticalSection(&_Lock);
}
