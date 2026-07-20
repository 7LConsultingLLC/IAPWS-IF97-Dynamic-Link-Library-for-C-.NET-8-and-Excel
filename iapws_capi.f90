! =============================================================================
! iapws_capi.f90
!
! C-callable (bind(C)) wrappers around iapws_api, exposing the library to
! .NET (via P/Invoke) and other non-Fortran callers via iso_c_binding.
! Every routine here is DLLEXPORT'd for use from IAPWSDLLLibrary.dll.
!
! REENTRANCY / THREAD SAFETY: every routine in this module is safe to call
! concurrently from multiple threads. There is no module-level mutable
! state -- results are returned either as plain intent(out) scalars/arrays
! or written into a caller-supplied buffer (see the string-output contract
! below). This was NOT always true: earlier revisions cached gas-name
! results in module-level arrays/pointers, which made those calls unsafe
! under concurrent use; that state has been removed.
!
! STRING/BUFFER OUTPUT CONTRACT (applies to capi_gases2 and any future
! variable-length string output added to this module):
!   - The caller supplies a buffer (`buf`) and its capacity in chars
!     (`buflen`).
!   - The function always returns the buffer length REQUIRED to hold the
!     full result, including the terminating null character.
!   - If `buflen` >= the required length, `buf` is filled with the
!     null-terminated result and the required length is still returned.
!   - If `buflen` < the required length (including buflen == 0, e.g. a
!     caller probing for the needed size), `buf` is left untouched. The
!     caller must allocate a buffer of at least the returned length and
!     call again.
!   - Buffers are caller-owned for the duration of the call; nothing
!     returned by this module is backed by storage that must outlive the
!     call, so there are no lifetime/ownership rules beyond the buffer
!     itself.
!
! Build order position: 10 (compiled last -- depends on iapws_api)
! =============================================================================
module iapws__capi
    !! C API.
    use iapws__common
    use iapws__api
    use steam_saturation_mix
    implicit none

    public :: capi_kd, capi_ngases, capi_gases2    !! G704

    public :: capi_psat, capi_Tsat, capi_wp, capi_wr, capi_wph !! R797

    ! R797 -- Region 1 (liquid) elemental properties, scalar + N-point batch
    public :: capi_r1_v, capi_r1_v_arr, capi_r1_h, capi_r1_h_arr, &
              capi_r1_u, capi_r1_u_arr, capi_r1_s, capi_r1_s_arr, &
              capi_r1_cp, capi_r1_cp_arr, capi_r1_cv, capi_r1_cv_arr, &
              capi_r1_w, capi_r1_w_arr

    ! R797 -- Region 2 (vapour) elemental properties, scalar + N-point batch
    public :: capi_r2_v, capi_r2_v_arr, capi_r2_h, capi_r2_h_arr, &
              capi_r2_u, capi_r2_u_arr, capi_r2_s, capi_r2_s_arr, &
              capi_r2_cp, capi_r2_cp_arr, capi_r2_cv, capi_r2_cv_arr, &
              capi_r2_w, capi_r2_w_arr

    ! Transport properties (R12-08, R15-11, R1-76), scalar + N-point batch
    public :: capi_mu_liq, capi_mu_liq_arr, capi_mu_vap, capi_mu_vap_arr, &
              capi_thcond_liq, capi_thcond_liq_arr, &
              capi_thcond_vap, capi_thcond_vap_arr, &
              capi_sigma_H2O, capi_sigma_H2O_arr

    public :: capi_Kw                                        !! R1124

    ! STEAM_SATURATION_MIX -- two-phase helpers, scalar + N-point batch
    public :: capi_satmix_sat_props, capi_satmix_sat_props_arr, &
              capi_satmix_sat_transport, capi_satmix_sat_transport_arr, &
              capi_satmix_mix_x, capi_satmix_mix_x_arr, &
              capi_satmix_quality_from_h, capi_satmix_quality_from_h_arr


contains


! ------------------------------------------------------------------------------
! G704

subroutine capi_kd(T, gas, heavywater, k, size_gas, size_T) bind(C, name="iapws_g704_kd")
    !DEC$ ATTRIBUTES DLLEXPORT :: capi_kd
    !! C wrapper for kd() (vapour-liquid distribution constant). Converts the
    !! C string `gas` to a Fortran character array before delegating.
    implicit none

    ! arguments
    integer(c_int), intent(in), value :: size_T !! Size of T and k.
    integer(c_int), intent(in), value :: size_gas !! Size of the gas string.
    real(c_double), intent(in) :: T(size_T) !! Temperature in K.
    type(c_ptr), intent(in), value :: gas !! Gas name (C string, not null-terminated -- length given by size_gas).
    integer(c_int), intent(in), value :: heavywater  !! Flag if D2O (1) is used or H2O(0).
    real(c_double), intent(inout) :: k(size_T) !! Vapor-liquid constant. Filled with NaNs if gas not found.

    ! variables
    character, pointer, dimension(:) :: c2f_gas
    character(len=size_gas) :: f_gas
    integer(int32) :: i

    call c_f_pointer(gas, c2f_gas, shape=[size_gas])

    do i=1, size_gas
        f_gas(i:i) = c2f_gas(i)
    enddo
    call kd(T, f_gas, heavywater, k)
end subroutine

function capi_ngases(heavywater) bind(C, name="iapws_g704_ngases") result(n)
    !DEC$ ATTRIBUTES DLLEXPORT :: capi_ngases
    !! C wrapper for ngases().
    implicit none

    ! arguments
    integer(c_int), intent(in), value :: heavywater
        !! Flag if D2O (1) is used or H2O(0).
    integer(c_int) :: n
        !! Number of gases.

    n = ngases(heavywater)
end function

function capi_gases2(heavywater, buf, buflen) bind(C, name="iapws_g704_gases2") result(needed)
    !DEC$ ATTRIBUTES DLLEXPORT :: capi_gases2
    !! C wrapper for gases2(). Returns the available gases as a single
    !! comma-delimited, null-terminated string into a caller-supplied
    !! buffer. See the module header for the buffer-size contract.
    implicit none

    ! arguments
    integer(c_int), intent(in), value :: heavywater
        !! Flag if D2O (1) is used or H2O(0).
    integer(c_int), intent(in), value :: buflen
        !! Capacity of buf, in chars.
    character(kind=c_char), intent(inout) :: buf(buflen)
        !! Caller-owned output buffer.
    integer(c_int) :: needed
        !! Required buffer length, including the terminating null character.

    ! variables
    character(len=:), allocatable :: f_str
    integer(int32) :: i

    call gases2(heavywater, f_str)
    needed = len(f_str) + 1

    if (buflen >= needed) then
        do i = 1, len(f_str)
            buf(i) = f_str(i:i)
        end do
        buf(needed) = c_null_char
    end if
end function
! ------------------------------------------------------------------------------



! ------------------------------------------------------------------------------
! R797
subroutine capi_psat(N, Ts, ps) bind(C, name="iapws_r797_psat")
    !DEC$ ATTRIBUTES DLLEXPORT :: capi_psat
    !! C wrapper for psat(). Array-valued (size N) like the Fortran original.

    integer(c_int), intent(in), value :: N        !! Size of Ts and ps.
    real(c_double), intent(in) :: Ts(N)           !! Saturation temperature in K.
    real(c_double), intent(out) :: ps(N)          !! Saturation pressure in MPa. Filled with nan if out of validity range.

    call psat(Ts, ps)

end subroutine

subroutine capi_Tsat(N, ps, Ts) bind(C, name="iapws_r797_Tsat")
    !DEC$ ATTRIBUTES DLLEXPORT :: capi_Tsat
    !! C wrapper for Tsat().

    integer(c_int), intent(in), value :: N        !! Size of ps and Ts.
    real(c_double), intent(in) ::   ps(N)         !! Saturation pressure in MPa.
    real(c_double), intent(out) ::  Ts(N)         !! Saturation temperature in K. Filled with nan if out of validity range.

    call Tsat(ps, Ts)
end subroutine

subroutine capi_wp(p, T, prop, res, N, len) bind(C, name="iapws_r797_wp")
    !DEC$ ATTRIBUTES DLLEXPORT :: capi_wp
    !! C wrapper for wp(). Converts the C string `prop` to a Fortran character
    !! before delegating. See the CAUTION note on wp() in iapws_api.f90 (and
    !! on find_region() in iapws_r797.f90) about ambiguity exactly on the
    !! saturation curve -- this wrapper inherits that limitation.
    !!
    !! Available properties:
    !!     * v: specific volume in m3/kg
    !!     * u: specific internal energy in kJ/kg
    !!     * s: specific entropy in kJ/kg
    !!     * h: specific enthalpy in kJ/kg/K
    !!     * cp: specific isobaric heat capacity in kJ/kg/K
    !!     * cv: specific isochoric heat capacity in kJ/kg/K
    !!     * w: speed of sound in m/s

    ! parameters
    integer(c_int), intent(in), value    :: len         !! Size of the prop string.
    integer(c_int), intent(in), value    :: N           !! Size of T and p.
    real(c_double), intent(in)           :: p(N)        !! Pressure in MPa.
    real(c_double), intent(in)           :: T(N)        !! Temperature in K.
    type(c_ptr), intent(in), value       :: prop        !! Water property (C string, not null-terminated -- length given by len).
    real(c_double), intent(out)          :: res(N)      !! Result. Filled with NaNs if gas not found.

    ! variables
    character, pointer, dimension(:) :: cprop
    character(len=len) :: fprop
    integer(int32) :: i

    call c_f_pointer(prop, cprop, shape=[len])

    do i=1, len
        fprop(i:i) = cprop(i)
    enddo

    call wp(p, T, fprop, res)
end subroutine

subroutine capi_wr(p, T, res, N) bind(C, name="iapws_r797_wr")
    !DEC$ ATTRIBUTES DLLEXPORT :: capi_wr
    !! C wrapper for wr() (region classifier). Subject to the same
    !! saturation-boundary caveat noted on capi_wp() above.

    ! parameters
    integer(c_int), intent(in), value :: N           !! Size of T and p.
    real(c_double), intent(in)           :: p(N)        !! Pressure in MPa.
    real(c_double), intent(in)           :: T(N)        !! Temperature in K.
    integer(c_int), intent(out)          :: res(N)      !! Regions.

    call wr(p, T, res)
end subroutine

subroutine capi_wph(p, T, res, N) bind(C, name="iapws_r797_wph")
    !DEC$ ATTRIBUTES DLLEXPORT :: capi_wph
    !! C wrapper for wph() (phase classifier). Subject to the same
    !! saturation-boundary caveat noted on capi_wp() above.

    ! parameters
    integer(c_int), intent(in), value             :: N           !! Size of T and p.
    real(c_double), intent(in)                    :: p(N)        !! Pressure in MPa.
    real(c_double), intent(in)                    :: T(N)        !! Temperature in K.
    character(len=1, kind=c_char), intent(out)     :: res(N)      !! Phases: 'l','v','c','s', or 'n'.

    call wph(p, T, res)
end subroutine
! ------------------------------------------------------------------------------
! R797 -- Region 1/2 elemental properties (scalar + N-point batch)

function capi_r1_v(p, T) bind(C, name="iapws_r797_r1_v") result(res)
    !DEC$ ATTRIBUTES DLLEXPORT :: capi_r1_v
    !! C wrapper for r1_v() (Region 1 (liquid) specific volume), single state point.
    real(c_double), intent(in), value :: p !! Pressure, MPa.
    real(c_double), intent(in), value :: T !! Temperature, K.
    real(c_double) :: res                  !! Region 1 (liquid) specific volume, m3/kg.

    res = r1_v(p, T)
end function

subroutine capi_r1_v_arr(p, T, res, N) bind(C, name="iapws_r797_r1_v_arr")
    !DEC$ ATTRIBUTES DLLEXPORT :: capi_r1_v_arr
    !! C wrapper for r1_v() (Region 1 (liquid) specific volume), N state points.
    integer(c_int), intent(in), value :: N !! Size of p, T, and res.
    real(c_double), intent(in)  :: p(N)     !! Pressure, MPa.
    real(c_double), intent(in)  :: T(N)     !! Temperature, K.
    real(c_double), intent(out) :: res(N)   !! Region 1 (liquid) specific volume, m3/kg.

    res = r1_v(p, T)
end subroutine

function capi_r1_h(p, T) bind(C, name="iapws_r797_r1_h") result(res)
    !DEC$ ATTRIBUTES DLLEXPORT :: capi_r1_h
    !! C wrapper for r1_h() (Region 1 (liquid) specific enthalpy), single state point.
    real(c_double), intent(in), value :: p !! Pressure, MPa.
    real(c_double), intent(in), value :: T !! Temperature, K.
    real(c_double) :: res                  !! Region 1 (liquid) specific enthalpy, kJ/kg.

    res = r1_h(p, T)
end function

subroutine capi_r1_h_arr(p, T, res, N) bind(C, name="iapws_r797_r1_h_arr")
    !DEC$ ATTRIBUTES DLLEXPORT :: capi_r1_h_arr
    !! C wrapper for r1_h() (Region 1 (liquid) specific enthalpy), N state points.
    integer(c_int), intent(in), value :: N !! Size of p, T, and res.
    real(c_double), intent(in)  :: p(N)     !! Pressure, MPa.
    real(c_double), intent(in)  :: T(N)     !! Temperature, K.
    real(c_double), intent(out) :: res(N)   !! Region 1 (liquid) specific enthalpy, kJ/kg.

    res = r1_h(p, T)
end subroutine

function capi_r1_u(p, T) bind(C, name="iapws_r797_r1_u") result(res)
    !DEC$ ATTRIBUTES DLLEXPORT :: capi_r1_u
    !! C wrapper for r1_u() (Region 1 (liquid) specific internal energy), single state point.
    real(c_double), intent(in), value :: p !! Pressure, MPa.
    real(c_double), intent(in), value :: T !! Temperature, K.
    real(c_double) :: res                  !! Region 1 (liquid) specific internal energy, kJ/kg.

    res = r1_u(p, T)
end function

subroutine capi_r1_u_arr(p, T, res, N) bind(C, name="iapws_r797_r1_u_arr")
    !DEC$ ATTRIBUTES DLLEXPORT :: capi_r1_u_arr
    !! C wrapper for r1_u() (Region 1 (liquid) specific internal energy), N state points.
    integer(c_int), intent(in), value :: N !! Size of p, T, and res.
    real(c_double), intent(in)  :: p(N)     !! Pressure, MPa.
    real(c_double), intent(in)  :: T(N)     !! Temperature, K.
    real(c_double), intent(out) :: res(N)   !! Region 1 (liquid) specific internal energy, kJ/kg.

    res = r1_u(p, T)
end subroutine

function capi_r1_s(p, T) bind(C, name="iapws_r797_r1_s") result(res)
    !DEC$ ATTRIBUTES DLLEXPORT :: capi_r1_s
    !! C wrapper for r1_s() (Region 1 (liquid) specific entropy), single state point.
    real(c_double), intent(in), value :: p !! Pressure, MPa.
    real(c_double), intent(in), value :: T !! Temperature, K.
    real(c_double) :: res                  !! Region 1 (liquid) specific entropy, kJ/(kg.K).

    res = r1_s(p, T)
end function

subroutine capi_r1_s_arr(p, T, res, N) bind(C, name="iapws_r797_r1_s_arr")
    !DEC$ ATTRIBUTES DLLEXPORT :: capi_r1_s_arr
    !! C wrapper for r1_s() (Region 1 (liquid) specific entropy), N state points.
    integer(c_int), intent(in), value :: N !! Size of p, T, and res.
    real(c_double), intent(in)  :: p(N)     !! Pressure, MPa.
    real(c_double), intent(in)  :: T(N)     !! Temperature, K.
    real(c_double), intent(out) :: res(N)   !! Region 1 (liquid) specific entropy, kJ/(kg.K).

    res = r1_s(p, T)
end subroutine

function capi_r1_cp(p, T) bind(C, name="iapws_r797_r1_cp") result(res)
    !DEC$ ATTRIBUTES DLLEXPORT :: capi_r1_cp
    !! C wrapper for r1_cp() (Region 1 (liquid) isobaric heat capacity), single state point.
    real(c_double), intent(in), value :: p !! Pressure, MPa.
    real(c_double), intent(in), value :: T !! Temperature, K.
    real(c_double) :: res                  !! Region 1 (liquid) isobaric heat capacity, kJ/(kg.K).

    res = r1_cp(p, T)
end function

subroutine capi_r1_cp_arr(p, T, res, N) bind(C, name="iapws_r797_r1_cp_arr")
    !DEC$ ATTRIBUTES DLLEXPORT :: capi_r1_cp_arr
    !! C wrapper for r1_cp() (Region 1 (liquid) isobaric heat capacity), N state points.
    integer(c_int), intent(in), value :: N !! Size of p, T, and res.
    real(c_double), intent(in)  :: p(N)     !! Pressure, MPa.
    real(c_double), intent(in)  :: T(N)     !! Temperature, K.
    real(c_double), intent(out) :: res(N)   !! Region 1 (liquid) isobaric heat capacity, kJ/(kg.K).

    res = r1_cp(p, T)
end subroutine

function capi_r1_cv(p, T) bind(C, name="iapws_r797_r1_cv") result(res)
    !DEC$ ATTRIBUTES DLLEXPORT :: capi_r1_cv
    !! C wrapper for r1_cv() (Region 1 (liquid) isochoric heat capacity), single state point.
    real(c_double), intent(in), value :: p !! Pressure, MPa.
    real(c_double), intent(in), value :: T !! Temperature, K.
    real(c_double) :: res                  !! Region 1 (liquid) isochoric heat capacity, kJ/(kg.K).

    res = r1_cv(p, T)
end function

subroutine capi_r1_cv_arr(p, T, res, N) bind(C, name="iapws_r797_r1_cv_arr")
    !DEC$ ATTRIBUTES DLLEXPORT :: capi_r1_cv_arr
    !! C wrapper for r1_cv() (Region 1 (liquid) isochoric heat capacity), N state points.
    integer(c_int), intent(in), value :: N !! Size of p, T, and res.
    real(c_double), intent(in)  :: p(N)     !! Pressure, MPa.
    real(c_double), intent(in)  :: T(N)     !! Temperature, K.
    real(c_double), intent(out) :: res(N)   !! Region 1 (liquid) isochoric heat capacity, kJ/(kg.K).

    res = r1_cv(p, T)
end subroutine

function capi_r1_w(p, T) bind(C, name="iapws_r797_r1_w") result(res)
    !DEC$ ATTRIBUTES DLLEXPORT :: capi_r1_w
    !! C wrapper for r1_w() (Region 1 (liquid) speed of sound), single state point.
    real(c_double), intent(in), value :: p !! Pressure, MPa.
    real(c_double), intent(in), value :: T !! Temperature, K.
    real(c_double) :: res                  !! Region 1 (liquid) speed of sound, m/s.

    res = r1_w(p, T)
end function

subroutine capi_r1_w_arr(p, T, res, N) bind(C, name="iapws_r797_r1_w_arr")
    !DEC$ ATTRIBUTES DLLEXPORT :: capi_r1_w_arr
    !! C wrapper for r1_w() (Region 1 (liquid) speed of sound), N state points.
    integer(c_int), intent(in), value :: N !! Size of p, T, and res.
    real(c_double), intent(in)  :: p(N)     !! Pressure, MPa.
    real(c_double), intent(in)  :: T(N)     !! Temperature, K.
    real(c_double), intent(out) :: res(N)   !! Region 1 (liquid) speed of sound, m/s.

    res = r1_w(p, T)
end subroutine

function capi_r2_v(p, T) bind(C, name="iapws_r797_r2_v") result(res)
    !DEC$ ATTRIBUTES DLLEXPORT :: capi_r2_v
    !! C wrapper for r2_v() (Region 2 (vapour) specific volume), single state point.
    real(c_double), intent(in), value :: p !! Pressure, MPa.
    real(c_double), intent(in), value :: T !! Temperature, K.
    real(c_double) :: res                  !! Region 2 (vapour) specific volume, m3/kg.

    res = r2_v(p, T)
end function

subroutine capi_r2_v_arr(p, T, res, N) bind(C, name="iapws_r797_r2_v_arr")
    !DEC$ ATTRIBUTES DLLEXPORT :: capi_r2_v_arr
    !! C wrapper for r2_v() (Region 2 (vapour) specific volume), N state points.
    integer(c_int), intent(in), value :: N !! Size of p, T, and res.
    real(c_double), intent(in)  :: p(N)     !! Pressure, MPa.
    real(c_double), intent(in)  :: T(N)     !! Temperature, K.
    real(c_double), intent(out) :: res(N)   !! Region 2 (vapour) specific volume, m3/kg.

    res = r2_v(p, T)
end subroutine

function capi_r2_h(p, T) bind(C, name="iapws_r797_r2_h") result(res)
    !DEC$ ATTRIBUTES DLLEXPORT :: capi_r2_h
    !! C wrapper for r2_h() (Region 2 (vapour) specific enthalpy), single state point.
    real(c_double), intent(in), value :: p !! Pressure, MPa.
    real(c_double), intent(in), value :: T !! Temperature, K.
    real(c_double) :: res                  !! Region 2 (vapour) specific enthalpy, kJ/kg.

    res = r2_h(p, T)
end function

subroutine capi_r2_h_arr(p, T, res, N) bind(C, name="iapws_r797_r2_h_arr")
    !DEC$ ATTRIBUTES DLLEXPORT :: capi_r2_h_arr
    !! C wrapper for r2_h() (Region 2 (vapour) specific enthalpy), N state points.
    integer(c_int), intent(in), value :: N !! Size of p, T, and res.
    real(c_double), intent(in)  :: p(N)     !! Pressure, MPa.
    real(c_double), intent(in)  :: T(N)     !! Temperature, K.
    real(c_double), intent(out) :: res(N)   !! Region 2 (vapour) specific enthalpy, kJ/kg.

    res = r2_h(p, T)
end subroutine

function capi_r2_u(p, T) bind(C, name="iapws_r797_r2_u") result(res)
    !DEC$ ATTRIBUTES DLLEXPORT :: capi_r2_u
    !! C wrapper for r2_u() (Region 2 (vapour) specific internal energy), single state point.
    real(c_double), intent(in), value :: p !! Pressure, MPa.
    real(c_double), intent(in), value :: T !! Temperature, K.
    real(c_double) :: res                  !! Region 2 (vapour) specific internal energy, kJ/kg.

    res = r2_u(p, T)
end function

subroutine capi_r2_u_arr(p, T, res, N) bind(C, name="iapws_r797_r2_u_arr")
    !DEC$ ATTRIBUTES DLLEXPORT :: capi_r2_u_arr
    !! C wrapper for r2_u() (Region 2 (vapour) specific internal energy), N state points.
    integer(c_int), intent(in), value :: N !! Size of p, T, and res.
    real(c_double), intent(in)  :: p(N)     !! Pressure, MPa.
    real(c_double), intent(in)  :: T(N)     !! Temperature, K.
    real(c_double), intent(out) :: res(N)   !! Region 2 (vapour) specific internal energy, kJ/kg.

    res = r2_u(p, T)
end subroutine

function capi_r2_s(p, T) bind(C, name="iapws_r797_r2_s") result(res)
    !DEC$ ATTRIBUTES DLLEXPORT :: capi_r2_s
    !! C wrapper for r2_s() (Region 2 (vapour) specific entropy), single state point.
    real(c_double), intent(in), value :: p !! Pressure, MPa.
    real(c_double), intent(in), value :: T !! Temperature, K.
    real(c_double) :: res                  !! Region 2 (vapour) specific entropy, kJ/(kg.K).

    res = r2_s(p, T)
end function

subroutine capi_r2_s_arr(p, T, res, N) bind(C, name="iapws_r797_r2_s_arr")
    !DEC$ ATTRIBUTES DLLEXPORT :: capi_r2_s_arr
    !! C wrapper for r2_s() (Region 2 (vapour) specific entropy), N state points.
    integer(c_int), intent(in), value :: N !! Size of p, T, and res.
    real(c_double), intent(in)  :: p(N)     !! Pressure, MPa.
    real(c_double), intent(in)  :: T(N)     !! Temperature, K.
    real(c_double), intent(out) :: res(N)   !! Region 2 (vapour) specific entropy, kJ/(kg.K).

    res = r2_s(p, T)
end subroutine

function capi_r2_cp(p, T) bind(C, name="iapws_r797_r2_cp") result(res)
    !DEC$ ATTRIBUTES DLLEXPORT :: capi_r2_cp
    !! C wrapper for r2_cp() (Region 2 (vapour) isobaric heat capacity), single state point.
    real(c_double), intent(in), value :: p !! Pressure, MPa.
    real(c_double), intent(in), value :: T !! Temperature, K.
    real(c_double) :: res                  !! Region 2 (vapour) isobaric heat capacity, kJ/(kg.K).

    res = r2_cp(p, T)
end function

subroutine capi_r2_cp_arr(p, T, res, N) bind(C, name="iapws_r797_r2_cp_arr")
    !DEC$ ATTRIBUTES DLLEXPORT :: capi_r2_cp_arr
    !! C wrapper for r2_cp() (Region 2 (vapour) isobaric heat capacity), N state points.
    integer(c_int), intent(in), value :: N !! Size of p, T, and res.
    real(c_double), intent(in)  :: p(N)     !! Pressure, MPa.
    real(c_double), intent(in)  :: T(N)     !! Temperature, K.
    real(c_double), intent(out) :: res(N)   !! Region 2 (vapour) isobaric heat capacity, kJ/(kg.K).

    res = r2_cp(p, T)
end subroutine

function capi_r2_cv(p, T) bind(C, name="iapws_r797_r2_cv") result(res)
    !DEC$ ATTRIBUTES DLLEXPORT :: capi_r2_cv
    !! C wrapper for r2_cv() (Region 2 (vapour) isochoric heat capacity), single state point.
    real(c_double), intent(in), value :: p !! Pressure, MPa.
    real(c_double), intent(in), value :: T !! Temperature, K.
    real(c_double) :: res                  !! Region 2 (vapour) isochoric heat capacity, kJ/(kg.K).

    res = r2_cv(p, T)
end function

subroutine capi_r2_cv_arr(p, T, res, N) bind(C, name="iapws_r797_r2_cv_arr")
    !DEC$ ATTRIBUTES DLLEXPORT :: capi_r2_cv_arr
    !! C wrapper for r2_cv() (Region 2 (vapour) isochoric heat capacity), N state points.
    integer(c_int), intent(in), value :: N !! Size of p, T, and res.
    real(c_double), intent(in)  :: p(N)     !! Pressure, MPa.
    real(c_double), intent(in)  :: T(N)     !! Temperature, K.
    real(c_double), intent(out) :: res(N)   !! Region 2 (vapour) isochoric heat capacity, kJ/(kg.K).

    res = r2_cv(p, T)
end subroutine

function capi_r2_w(p, T) bind(C, name="iapws_r797_r2_w") result(res)
    !DEC$ ATTRIBUTES DLLEXPORT :: capi_r2_w
    !! C wrapper for r2_w() (Region 2 (vapour) speed of sound), single state point.
    real(c_double), intent(in), value :: p !! Pressure, MPa.
    real(c_double), intent(in), value :: T !! Temperature, K.
    real(c_double) :: res                  !! Region 2 (vapour) speed of sound, m/s.

    res = r2_w(p, T)
end function

subroutine capi_r2_w_arr(p, T, res, N) bind(C, name="iapws_r797_r2_w_arr")
    !DEC$ ATTRIBUTES DLLEXPORT :: capi_r2_w_arr
    !! C wrapper for r2_w() (Region 2 (vapour) speed of sound), N state points.
    integer(c_int), intent(in), value :: N !! Size of p, T, and res.
    real(c_double), intent(in)  :: p(N)     !! Pressure, MPa.
    real(c_double), intent(in)  :: T(N)     !! Temperature, K.
    real(c_double), intent(out) :: res(N)   !! Region 2 (vapour) speed of sound, m/s.

    res = r2_w(p, T)
end subroutine

! ------------------------------------------------------------------------------
! Transport properties -- R12-08 viscosity, R15-11 thermal conductivity,
! R1-76 surface tension (scalar + N-point batch)

function capi_mu_liq(p, T) bind(C, name="iapws_r12_08_mu_liq") result(res)
    !DEC$ ATTRIBUTES DLLEXPORT :: capi_mu_liq
    !! C wrapper for mu_liq() (Liquid dynamic viscosity, R12-08), single state point.
    real(c_double), intent(in), value :: p !! Pressure, MPa.
    real(c_double), intent(in), value :: T !! Temperature, K.
    real(c_double) :: res                  !! Liquid dynamic viscosity, microPa.s.

    res = mu_liq(p, T)
end function

subroutine capi_mu_liq_arr(p, T, res, N) bind(C, name="iapws_r12_08_mu_liq_arr")
    !DEC$ ATTRIBUTES DLLEXPORT :: capi_mu_liq_arr
    !! C wrapper for mu_liq() (Liquid dynamic viscosity, R12-08), N state points.
    integer(c_int), intent(in), value :: N !! Size of p, T, and res.
    real(c_double), intent(in)  :: p(N)     !! Pressure, MPa.
    real(c_double), intent(in)  :: T(N)     !! Temperature, K.
    real(c_double), intent(out) :: res(N)   !! Liquid dynamic viscosity, microPa.s.

    res = mu_liq(p, T)
end subroutine

function capi_mu_vap(p, T) bind(C, name="iapws_r12_08_mu_vap") result(res)
    !DEC$ ATTRIBUTES DLLEXPORT :: capi_mu_vap
    !! C wrapper for mu_vap() (Vapour dynamic viscosity, R12-08), single state point.
    real(c_double), intent(in), value :: p !! Pressure, MPa.
    real(c_double), intent(in), value :: T !! Temperature, K.
    real(c_double) :: res                  !! Vapour dynamic viscosity, microPa.s.

    res = mu_vap(p, T)
end function

subroutine capi_mu_vap_arr(p, T, res, N) bind(C, name="iapws_r12_08_mu_vap_arr")
    !DEC$ ATTRIBUTES DLLEXPORT :: capi_mu_vap_arr
    !! C wrapper for mu_vap() (Vapour dynamic viscosity, R12-08), N state points.
    integer(c_int), intent(in), value :: N !! Size of p, T, and res.
    real(c_double), intent(in)  :: p(N)     !! Pressure, MPa.
    real(c_double), intent(in)  :: T(N)     !! Temperature, K.
    real(c_double), intent(out) :: res(N)   !! Vapour dynamic viscosity, microPa.s.

    res = mu_vap(p, T)
end subroutine

function capi_thcond_liq(p, T) bind(C, name="iapws_r15_11_thcond_liq") result(res)
    !DEC$ ATTRIBUTES DLLEXPORT :: capi_thcond_liq
    !! C wrapper for thcond_liq() (Liquid thermal conductivity, R15-11), single state point.
    real(c_double), intent(in), value :: p !! Pressure, MPa.
    real(c_double), intent(in), value :: T !! Temperature, K.
    real(c_double) :: res                  !! Liquid thermal conductivity, mW/(m.K).

    res = thcond_liq(p, T)
end function

subroutine capi_thcond_liq_arr(p, T, res, N) bind(C, name="iapws_r15_11_thcond_liq_arr")
    !DEC$ ATTRIBUTES DLLEXPORT :: capi_thcond_liq_arr
    !! C wrapper for thcond_liq() (Liquid thermal conductivity, R15-11), N state points.
    integer(c_int), intent(in), value :: N !! Size of p, T, and res.
    real(c_double), intent(in)  :: p(N)     !! Pressure, MPa.
    real(c_double), intent(in)  :: T(N)     !! Temperature, K.
    real(c_double), intent(out) :: res(N)   !! Liquid thermal conductivity, mW/(m.K).

    res = thcond_liq(p, T)
end subroutine

function capi_thcond_vap(p, T) bind(C, name="iapws_r15_11_thcond_vap") result(res)
    !DEC$ ATTRIBUTES DLLEXPORT :: capi_thcond_vap
    !! C wrapper for thcond_vap() (Vapour thermal conductivity, R15-11), single state point.
    real(c_double), intent(in), value :: p !! Pressure, MPa.
    real(c_double), intent(in), value :: T !! Temperature, K.
    real(c_double) :: res                  !! Vapour thermal conductivity, mW/(m.K).

    res = thcond_vap(p, T)
end function

subroutine capi_thcond_vap_arr(p, T, res, N) bind(C, name="iapws_r15_11_thcond_vap_arr")
    !DEC$ ATTRIBUTES DLLEXPORT :: capi_thcond_vap_arr
    !! C wrapper for thcond_vap() (Vapour thermal conductivity, R15-11), N state points.
    integer(c_int), intent(in), value :: N !! Size of p, T, and res.
    real(c_double), intent(in)  :: p(N)     !! Pressure, MPa.
    real(c_double), intent(in)  :: T(N)     !! Temperature, K.
    real(c_double), intent(out) :: res(N)   !! Vapour thermal conductivity, mW/(m.K).

    res = thcond_vap(p, T)
end subroutine

function capi_sigma_H2O(T) bind(C, name="iapws_r1_76_sigma_H2O") result(res)
    !DEC$ ATTRIBUTES DLLEXPORT :: capi_sigma_H2O
    !! C wrapper for sigma_H2O() (surface tension, R1-76 rev. 2014), single T.
    real(c_double), intent(in), value :: T !! Temperature, K.
    real(c_double) :: res                  !! Surface tension, N/m.

    res = sigma_H2O(T)
end function

subroutine capi_sigma_H2O_arr(T, res, N) bind(C, name="iapws_r1_76_sigma_H2O_arr")
    !DEC$ ATTRIBUTES DLLEXPORT :: capi_sigma_H2O_arr
    !! C wrapper for sigma_H2O() (surface tension, R1-76 rev. 2014), N temperatures.
    integer(c_int), intent(in), value :: N !! Size of T and res.
    real(c_double), intent(in)  :: T(N)    !! Temperature, K.
    real(c_double), intent(out) :: res(N)  !! Surface tension, N/m.

    res = sigma_H2O(T)
end subroutine

! ------------------------------------------------------------------------------


! ------------------------------------------------------------------------------
! R1124
subroutine capi_Kw(N, T, rhow, k) bind(C, name="iapws_r1124_Kw")
    !DEC$ ATTRIBUTES DLLEXPORT :: capi_Kw
    !! C wrapper for Kw() (ionization constant).

    ! arguments
    integer(c_int), intent(in), value :: N              !! Size of T, rhow and k.
    real(c_double), intent(in) :: T(N)                  !! Temperature in K.
    real(c_double), intent(in) :: rhow(N)               !! Mass density in g.cm^{-3}.
    real(c_double), intent(out) :: k(N)                 !! Ionization constant. Filled with NaN if out of validity range.

    call Kw(T, rhow, k)
end subroutine
! ------------------------------------------------------------------------------

! ------------------------------------------------------------------------------
! STEAM_SATURATION_MIX -- two-phase (quality-mixed) helper layer.
! Not an IAPWS release module; bind(C) names are prefixed "iapws_satmix_"
! rather than a release number.

subroutine capi_satmix_sat_props(P, T, vf, vg, hf, hg, uf, ug, sf, sg) &
        bind(C, name="iapws_satmix_sat_props")
    !DEC$ ATTRIBUTES DLLEXPORT :: capi_satmix_sat_props
    !! C wrapper for sat_props(), single pressure.
    real(c_double), intent(in), value  :: P        !! Saturation pressure, MPa (abs).
    real(c_double), intent(out)        :: T        !! Saturation temperature, K.
    real(c_double), intent(out)        :: vf, vg   !! Specific volume, m3/kg (liquid, vapour).
    real(c_double), intent(out)        :: hf, hg   !! Enthalpy, kJ/kg.
    real(c_double), intent(out)        :: uf, ug   !! Internal energy, kJ/kg.
    real(c_double), intent(out)        :: sf, sg   !! Entropy, kJ/(kg.K).

    call sat_props(P, T, vf, vg, hf, hg, uf, ug, sf, sg)
end subroutine

subroutine capi_satmix_sat_props_arr(P, T, vf, vg, hf, hg, uf, ug, sf, sg, N) &
        bind(C, name="iapws_satmix_sat_props_arr")
    !DEC$ ATTRIBUTES DLLEXPORT :: capi_satmix_sat_props_arr
    !! C wrapper for sat_props(), N pressures.
    integer(c_int), intent(in), value :: N          !! Size of every array below.
    real(c_double), intent(in)  :: P(N)              !! Saturation pressure, MPa (abs).
    real(c_double), intent(out) :: T(N)              !! Saturation temperature, K.
    real(c_double), intent(out) :: vf(N), vg(N)      !! Specific volume, m3/kg (liquid, vapour).
    real(c_double), intent(out) :: hf(N), hg(N)      !! Enthalpy, kJ/kg.
    real(c_double), intent(out) :: uf(N), ug(N)      !! Internal energy, kJ/kg.
    real(c_double), intent(out) :: sf(N), sg(N)      !! Entropy, kJ/(kg.K).
    integer(int32) :: i

    do i = 1, N
        call sat_props(P(i), T(i), vf(i), vg(i), hf(i), hg(i), uf(i), ug(i), sf(i), sg(i))
    end do
end subroutine

subroutine capi_satmix_sat_transport(P, T, muf, mug, kf, kg) &
        bind(C, name="iapws_satmix_sat_transport")
    !DEC$ ATTRIBUTES DLLEXPORT :: capi_satmix_sat_transport
    !! C wrapper for sat_transport(), single state point. T should be
    !! Tsat(P), e.g. as returned by capi_satmix_sat_props().
    real(c_double), intent(in), value :: P         !! Pressure, MPa.
    real(c_double), intent(in), value :: T         !! Temperature, K.
    real(c_double), intent(out)       :: muf, mug  !! Dynamic viscosity, microPa.s (liquid, vapour).
    real(c_double), intent(out)       :: kf, kg    !! Thermal conductivity, mW/(m.K).

    call sat_transport(P, T, muf, mug, kf, kg)
end subroutine

subroutine capi_satmix_sat_transport_arr(P, T, muf, mug, kf, kg, N) &
        bind(C, name="iapws_satmix_sat_transport_arr")
    !DEC$ ATTRIBUTES DLLEXPORT :: capi_satmix_sat_transport_arr
    !! C wrapper for sat_transport(), N state points.
    integer(c_int), intent(in), value :: N           !! Size of every array below.
    real(c_double), intent(in)  :: P(N), T(N)        !! Pressure MPa, temperature K.
    real(c_double), intent(out) :: muf(N), mug(N)    !! Dynamic viscosity, microPa.s (liquid, vapour).
    real(c_double), intent(out) :: kf(N), kg(N)      !! Thermal conductivity, mW/(m.K).

    muf = mu_liq(P, T);      mug = mu_vap(P, T)
    kf  = thcond_liq(P, T);  kg  = thcond_vap(P, T)
end subroutine

function capi_satmix_mix_x(propf, propg, x) bind(C, name="iapws_satmix_mix_x") result(prop)
    !DEC$ ATTRIBUTES DLLEXPORT :: capi_satmix_mix_x
    !! C wrapper for mix_x() (quality-weighted mixture), single value.
    !! Valid only for v, h, u, s -- see steam_saturation_mix.f90 header.
    real(c_double), intent(in), value :: propf, propg !! Saturated liquid / vapour property value.
    real(c_double), intent(in), value :: x            !! Quality (vapour mass fraction), nominally 0..1.
    real(c_double) :: prop

    prop = mix_x(propf, propg, x)
end function

subroutine capi_satmix_mix_x_arr(propf, propg, x, prop, N) bind(C, name="iapws_satmix_mix_x_arr")
    !DEC$ ATTRIBUTES DLLEXPORT :: capi_satmix_mix_x_arr
    !! C wrapper for mix_x(), N values.
    integer(c_int), intent(in), value :: N            !! Size of every array below.
    real(c_double), intent(in)  :: propf(N), propg(N)  !! Saturated liquid / vapour property value.
    real(c_double), intent(in)  :: x(N)                !! Quality (vapour mass fraction), nominally 0..1.
    real(c_double), intent(out) :: prop(N)

    prop = mix_x(propf, propg, x)
end subroutine

function capi_satmix_quality_from_h(h, hf, hg) bind(C, name="iapws_satmix_quality_from_h") result(x)
    !DEC$ ATTRIBUTES DLLEXPORT :: capi_satmix_quality_from_h
    !! C wrapper for quality_from_h(), single value. Does NOT clamp to
    !! [0,1] -- a result outside that range means the state is single-phase.
    real(c_double), intent(in), value :: h, hf, hg
    real(c_double) :: x

    x = quality_from_h(h, hf, hg)
end function

subroutine capi_satmix_quality_from_h_arr(h, hf, hg, x, N) bind(C, name="iapws_satmix_quality_from_h_arr")
    !DEC$ ATTRIBUTES DLLEXPORT :: capi_satmix_quality_from_h_arr
    !! C wrapper for quality_from_h(), N values.
    integer(c_int), intent(in), value :: N
    real(c_double), intent(in)  :: h(N), hf(N), hg(N)
    real(c_double), intent(out) :: x(N)

    x = quality_from_h(h, hf, hg)
end subroutine
! ------------------------------------------------------------------------------

end module iapws__capi
