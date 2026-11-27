/**
 * Ascend Clinics scheduling rules and clinic-time helpers shared by the agent actions.
 * All business-rule values live here so a rule change is a one-line edit.
 */
public with sharing class AC_ClinicRules {
    public static final String TIME_ZONE_ID = 'America/New_York';
    public static final String TIME_ZONE_LABEL = 'ET';
    public static final Integer OPEN_HOUR = 9;
    public static final Integer CLOSE_HOUR = 17;
    public static final Integer APPOINTMENT_MINUTES = 30;
    public static final Integer MAX_DAYS_AHEAD = 30;
    public static final Integer MIN_NOTICE_HOURS = 24;

    public static final String STATUS_SCHEDULED = 'Scheduled';
    public static final String STATUS_RESCHEDULED = 'Rescheduled';
    public static final String STATUS_CANCELLED = 'Cancelled';
    public static final Set<String> ACTIVE_STATUSES = new Set<String>{ STATUS_SCHEDULED, STATUS_RESCHEDULED };

    // 7 Jan 1900 was a Sunday.
    private static final Date KNOWN_SUNDAY = Date.newInstance(1900, 1, 7);
    private static final Pattern LOCAL_DATETIME = Pattern.compile(
        '^\\s*(\\d{4})-(\\d{1,2})-(\\d{1,2})[T ]+(\\d{1,2}):(\\d{2})(?::\\d{2}(?:\\.\\d+)?)?\\s*([AaPp][Mm])?.*$'
    );

    public static TimeZone clinicTimeZone() {
        return TimeZone.getTimeZone(TIME_ZONE_ID);
    }

    /** Converts a clinic wall-clock date and time to an absolute Datetime. */
    public static Datetime toInstant(Date localDay, Time localTime) {
        Datetime asGmt = Datetime.newInstanceGmt(localDay, localTime);
        Integer offsetMs = clinicTimeZone().getOffset(asGmt);
        Datetime result = asGmt.addSeconds(-offsetMs / 1000);
        Integer correctedOffsetMs = clinicTimeZone().getOffset(result);
        if (correctedOffsetMs != offsetMs) {
            result = asGmt.addSeconds(-correctedOffsetMs / 1000);
        }
        return result;
    }

    /**
     * Parses "YYYY-MM-DD HH:MM" (or with a "T" separator, optional seconds, optional AM/PM)
     * as clinic local time. Any offset or "Z" suffix is ignored. Returns null if unparseable.
     */
    public static Datetime parseLocalDateTime(String value) {
        if (String.isBlank(value)) {
            return null;
        }
        Matcher m = LOCAL_DATETIME.matcher(value);
        if (!m.matches()) {
            return null;
        }
        Integer year = Integer.valueOf(m.group(1));
        Integer month = Integer.valueOf(m.group(2));
        Integer day = Integer.valueOf(m.group(3));
        Integer hour = Integer.valueOf(m.group(4));
        Integer minute = Integer.valueOf(m.group(5));
        String meridiem = m.group(6);
        if (meridiem != null) {
            if (hour < 1 || hour > 12) {
                return null;
            }
            Boolean isPm = meridiem.toUpperCase() == 'PM';
            hour = Math.mod(hour, 12) + (isPm ? 12 : 0);
        }
        if (month < 1 || month > 12 || day < 1 || day > Date.daysInMonth(year, month) || hour > 23 || minute > 59) {
            return null;
        }
        return toInstant(Date.newInstance(year, month, day), Time.newInstance(hour, minute, 0, 0));
    }

    public static Date localDate(Datetime value) {
        return Date.valueOf(value.format('yyyy-MM-dd', TIME_ZONE_ID));
    }

    public static Integer localMinuteOfDay(Datetime value) {
        return Integer.valueOf(value.format('H', TIME_ZONE_ID)) * 60 + Integer.valueOf(value.format('m', TIME_ZONE_ID));
    }

    /** 0 = Sunday ... 6 = Saturday. */
    public static Integer dayOfWeek(Date value) {
        return Math.mod(KNOWN_SUNDAY.daysBetween(value), 7);
    }

    public static Boolean isWeekday(Date value) {
        Integer dow = dayOfWeek(value);
        return dow != 0 && dow != 6;
    }

    public static Boolean isWithinClinicHours(Datetime start) {
        Integer startMinute = localMinuteOfDay(start);
        return startMinute >= OPEN_HOUR * 60 && startMinute + APPOINTMENT_MINUTES <= CLOSE_HOUR * 60;
    }

    public static Datetime latestAllowedStart() {
        return toInstant(localDate(Datetime.now()).addDays(MAX_DAYS_AHEAD), Time.newInstance(CLOSE_HOUR, 0, 0, 0))
            .addMinutes(-APPOINTMENT_MINUTES);
    }

    public static Boolean isInsideNoticeWindow(Datetime appointmentTime) {
        return appointmentTime < Datetime.now().addHours(MIN_NOTICE_HOURS);
    }

    public static String formatForPatient(Datetime value) {
        return value.format('EEEE d MMMM yyyy \'at\' h:mm a', TIME_ZONE_ID) + ' ' + TIME_ZONE_LABEL;
    }

    /** The "YYYY-MM-DD HH:MM" clinic-time format the Reschedule Appointment action accepts. */
    public static String formatForAction(Datetime value) {
        return value.format('yyyy-MM-dd HH:mm', TIME_ZONE_ID);
    }

    public static Boolean overlaps(Datetime firstStart, Datetime secondStart) {
        return Math.abs(firstStart.getTime() - secondStart.getTime()) < APPOINTMENT_MINUTES * 60000L;
    }

    public static String formatTime(Integer hour24, Integer minute) {
        return Datetime.newInstanceGmt(2000, 1, 1, hour24, minute, 0).formatGmt('h:mm a');
    }

    public static String hoursDescription() {
        Integer lastStart = CLOSE_HOUR * 60 - APPOINTMENT_MINUTES;
        return 'Monday to Friday, with start times from ' + formatTime(OPEN_HOUR, 0) + ' to ' +
            formatTime(lastStart / 60, Math.mod(lastStart, 60)) + ' ' + TIME_ZONE_LABEL;
    }

    public static Id toContactId(String value) {
        if (String.isBlank(value)) {
            return null;
        }
        try {
            Id candidate = Id.valueOf(value.trim());
            return candidate.getSobjectType() == Contact.SObjectType ? candidate : null;
        } catch (Exception e) {
            return null;
        }
    }
}
