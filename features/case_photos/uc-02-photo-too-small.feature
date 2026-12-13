@UC-02
Feature: UC-02 An editor tries a case photo that is too small
  A photo with either side under 250 pixels would blur if it were stretched
  to fill the 250x250 case picture, so it is refused with its size.

  Background:
    Given I am signed in as an editor
    And a case exists

  Scenario Outline: A photo with a side under 250 pixels is refused (<photo>)
    When I upload "<photo>" on the case's edit page
    Then the case is not saved
    And I see "is <size> pixels. Case photos must be at least 250x250 pixels"
    And the case has no photo

    Examples:
      | photo             | size    |
      | small_200x200.png | 200x200 |
      | short_600x180.gif | 600x180 |

  Scenario: The current photo stays when a too-small photo is refused
    Given the case already has the photo "portrait_400x500.png"
    When I upload "small_200x200.png" on the case's edit page
    Then I see "is 200x200 pixels. Case photos must be at least 250x250 pixels"
    And the case's photo is "portrait_400x500.png"
